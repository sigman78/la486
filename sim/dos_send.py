"""Test of tools/send.py with RECV.COM and its loader: a small PC on a pseudo terminal. The CPU is unicorn's (build/dosvenv, see
sim/dos_send.sh); the keyboard path is modelled after ps2_device.v, kbd_hotkey.v and kbc8042.v, pauses included; DOS is a few functions
that work on a folder. The fast port is host_port.v's; both ends hear rubbish if their rates differ. `spoil` changes or loses a byte now and then. The board itself comes after this."""
import os, pty, random, re, select, struct, subprocess, sys, termios, time, threading, tty
from unicorn import *
from unicorn.x86_const import *

OUT = sys.argv[1]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT + "/tools")
import console


class PC:
    def __init__(self, disk, pace=0.0012, spoil=0, deaf=0, port=False, dull=False):
        self.has_port, self.dull, self.ctl, self.rx, self.used_port = port, dull, 0, bytearray(), 0     # dull: the fast rate does not get through
        self.disk, self.pace, self.spoil, self.deaf = disk, pace, spoil, deaf
        os.makedirs(disk, exist_ok=True)
        self.m, s = pty.openpty(); tty.setraw(s); self.port = os.ttyname(s); self.slave = s
        self.fifo, self.obf, self.obuf, self.ready, self.cmd, self.pend, self.reply = [], False, 0, 0.0, 0x47, 0, []
        self.e0 = self.f0 = self.menu = False
        self.held, self.lost, self.count, self.screen, self.stop, self.runs = set(), 0, 0, "", False, []
        self.busy = False; self.shift = self.alt = False; self.up = False; self.number = ""; self.text = bytearray(); self.typing = None
        self.thread = threading.Thread(target=self.live, daemon=True); self.thread.start()

    # ---- the keyboard path
    def agree(self):
        fast = termios.tcgetattr(self.slave)[4] == termios.B3000000
        return fast == bool(self.ctl & 2) and not (fast and self.dull)

    def arrive(self):
        while len(self.rx) < 1984 and select.select([self.m], [], [], 0)[0]:
            got = os.read(self.m, 64)
            if not self.agree(): got = b"\0" * (6 * len(got)) if self.ctl & 2 else b""
            for b in got:
                self.count += 1
                if self.spoil and self.busy and self.count % self.spoil == 0:
                    if random.random() < 0.5: continue
                    b ^= 1 << random.randrange(8)
                if self.ctl & 1: self.rx.append(b); self.used_port += 1; continue
                if self.menu: continue
                if b == 0xE0: self.e0 = True; continue
                if b == 0xF0: self.f0 = True; continue
                out = ([0xE0] if self.e0 else []) + ([0xF0] if self.f0 else []) + [b]
                key = (self.e0, b)
                if b == 0x7E and not self.f0 and not self.e0 and any(k[1] == 0x14 for k in self.held) and any(k[1] == 0x11 for k in self.held):
                    self.menu = True; print("the disc menu opened: the keyboard is gone"); continue
                if b in (0x14, 0x11):
                    (self.held.discard if self.f0 else self.held.add)(key)
                self.e0 = self.f0 = False
                for x in out:
                    if len(self.fifo) < 14: self.fifo.append(x)
                    else: self.lost += 1

    def step(self):
        self.arrive()
        if not self.obf and self.reply: self.obuf, self.obf = self.reply.pop(0), True
        elif not self.obf and self.fifo and not self.cmd & 0x10 and time.monotonic() >= self.ready:
            self.obuf, self.obf = self.fifo.pop(0), True

    def inp(self, uc, port, size, _):
        self.step()
        if port == 0x64: return 0x10 | self.obf
        if port == 0x60:
            self.obf, self.ready = False, time.monotonic() + self.pace
            return self.obuf
        if port in (0x208, 0x209):
            if not self.has_port: return (1 << 8 * size) - 1
            state = 0xA0 | (self.ctl & 2) | bool(self.rx)
            return state if port == 0x209 else state << 8 | (self.rx.pop(0) if self.rx else 0x55)
        raise Exception(f"in {port:x}")

    def outp(self, uc, port, size, value, _):
        if port == 0xE9: self.said.append(value); (value == 10) and self.flush()
        elif port == 0x64:
            os.write(self.m, b"{%02x}" % value); self.pend = 0
            if value == 0x20: self.reply.append(self.cmd)
            elif value == 0x60: self.pend = 0x60
            elif value == 0xAD: self.cmd |= 0x10
            else: raise Exception(f"command {value:x}")
        elif port == 0x60:
            os.write(self.m, b"(%02x)" % value)
            if self.pend == 0x60: self.cmd = value & 0x77
            self.pend = 0
        elif port == 0x209 and self.has_port: self.ctl = value & 3; self.rx.clear()
        else: raise Exception(f"out {port:x}")

    def flush(self):
        line = bytes(self.said); self.said.clear()
        self.answers += 1
        if self.deaf and self.answers % self.deaf == 0: line = b"\n"                 # an answer that got lost
        if not self.agree(): os.write(self.m, b"\xff\0\xfe"); return
        os.write(self.m, b"|30|" + line[:1] + b"|20|" + line[1:])                     # disk messages in the middle

    # ---- a program
    def run(self, image):
        uc = self.uc = Uc(UC_ARCH_X86, UC_MODE_16)
        self.said, self.answers, self.files, self.busy, self.done = bytearray(), 0, {}, False, None
        uc.mem_map(0, 0x110000)
        SEG = 0x2000
        for r in (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS): uc.reg_write(r, SEG)
        uc.mem_write(SEG * 16, os.urandom(0x10000)); uc.mem_write(SEG * 16 + 0x100, image)
        uc.reg_write(UC_X86_REG_SP, 0xFFFE)
        self.at = lambda off, n: bytes(uc.mem_read(SEG * 16 + (off & 0xFFFF), n))
        self.to = lambda off, d: uc.mem_write(SEG * 16 + off, bytes(d))
        uc.hook_add(UC_HOOK_INSN, self.inp, None, 1, 0, UC_X86_INS_IN)
        uc.hook_add(UC_HOOK_INSN, self.outp, None, 1, 0, UC_X86_INS_OUT)
        uc.hook_add(UC_HOOK_INTR, self.dos)
        ip = 0x100; t0 = time.monotonic()
        while self.done is None and not self.stop:
            uc.mem_write(0x46C, struct.pack("<I", int((time.monotonic() - t0) * 18.2) & 0xFFFFFFFF))
            uc.emu_start(SEG * 16 + ip, 0, count=3000)
            ip = uc.reg_read(UC_X86_REG_IP)
        self.busy = False
        assert not self.files or self.stop, "a file was left open"
        return self.done

    def path(self, p):
        p = p.split(b"\0")[0].decode("ascii").upper(); assert p.startswith("C:\\"), p
        for part in p[3:].split("\\"): assert re.fullmatch(r"[^.\\]{1,8}(\.[^.\\]{1,3})?", part), p
        return os.path.join(self.disk, *p[3:].split("\\"))

    def dos(self, uc, n, _):
        R = lambda r: uc.reg_read(r)
        ax, bx, cx, dx = R(UC_X86_REG_AX), R(UC_X86_REG_BX), R(UC_X86_REG_CX), R(UC_X86_REG_DX)
        assert n == 0x21, f"int {n:x}"
        ah, error = ax >> 8, None
        def end(v=None, e=None):
            fl = uc.reg_read(UC_X86_REG_EFLAGS); uc.reg_write(UC_X86_REG_EFLAGS, fl | 1 if e else fl & ~1)
            if e or v is not None: uc.reg_write(UC_X86_REG_AX, e or v)
        name = lambda: self.path(self.at(dx, 100))
        if ah == 9: s = self.at(dx, 200).split(b"$")[0].decode(); self.screen += s; self.busy = True; end()
        elif ah == 2: self.screen += chr(dx & 255); end()
        elif ah == 0x25: end()
        elif ah == 0x2B: self.date = (cx, dx >> 8, dx & 255); end(0)
        elif ah == 0x2D: self.clock = (*self.date, cx >> 8, cx & 255, dx >> 8); end(0)
        elif ah == 0x4C: self.done = ax & 255; self.busy = False; uc.emu_stop()
        elif ah in (0x3C, 0x5B):
            p = name()
            if ah == 0x5B and os.path.exists(p): end(e=0x50)
            elif os.path.isdir(p): end(e=5)
            elif not os.path.isdir(os.path.dirname(p)): end(e=3)
            else: self.files[5] = open(p, "w+b"); end(5)
        elif ah == 0x3D:
            p = name()
            if not os.path.isfile(p): end(e=2)
            else: self.files[5] = open(p, "rb"); end(5)
        elif ah == 0x40:
            if bx not in self.files: end(e=6)
            else:
                time.sleep(0.02)
                full = getattr(self, "room", 1 << 30) < cx
                self.room = getattr(self, "room", 1 << 30) - cx
                self.files[bx].write(self.at(dx, 0 if full else cx)); end(0 if full else cx)
        elif ax == 0x4200: self.files[bx].seek(cx << 16 | dx); end(dx)
        elif ah == 0x3F: d = self.files[bx].read(cx); self.to(dx, d); end(len(d))
        elif ax == 0x5701:
            if bx not in self.files: end(e=6)
            else: self.stamp = (cx, dx); end()
        elif ah == 0x3E:
            if bx not in self.files: end(e=6)
            else: self.files.pop(bx).close(); end()
        elif ah == 0x39:
            p = name()
            if os.path.exists(p): end(e=5)
            elif not os.path.isdir(os.path.dirname(p)): end(e=3)
            else: os.mkdir(p); end()
        elif ah == 0x41:
            p = name()
            if not os.path.isfile(p): end(e=2)
            else: os.remove(p); end()
        else: raise Exception(f"int 21h, ax={ax:04x}")

    # ---- the prompt: what is typed, as command.com takes it
    CODES = {c: k for k, c in console.CODE.items()}
    def live(self):
        try:
            while not self.stop:
                self.step()
                if not self.obf: time.sleep(0.0003); continue
                code = self.obuf; self.obf, self.ready = False, time.monotonic() + self.pace
                if code == 0xF0: self.up = True; continue
                up, self.up = self.up, False
                if code == 0x12: self.shift = not up
                elif code == 0x11:
                    self.alt = not up
                    if up and self.number: self.char(int(self.number) & 255); self.number = ""
                elif up: pass
                elif code in PAD and self.alt: self.number += str(PAD[code])
                elif code == 0x5A: self.enter()
                elif code == 0x0B: self.char(26)
                elif code in self.CODES:
                    c = self.CODES[code]
                    if self.shift: c = {v: k for k, v in console.SHIFTED.items()}.get(c, c.upper())
                    self.char(ord(c))
        except Exception as e:
            self.crash = e; print("the PC stopped:", repr(e))

    def char(self, b):
        assert b == 26 or b >= 32 and b != 127, f"the character {b} cannot be typed"
        self.text.append(b)

    def enter(self):
        t, self.text = bytes(self.text), bytearray()
        if self.typing:
            assert t.endswith(b"\x1a"), t
            open(self.typing, "wb").write(t[:-1]); self.typing = None; return
        words = t.decode("latin-1").strip().upper().split()
        if not words: return
        self.runs.append(" ".join(words))
        if words[0] == "DEL":
            p = self.path(words[1].encode()); os.path.exists(p) and os.remove(p)
        elif words[:2] == ["COPY", "CON"]:
            self.typing = self.path(words[2].encode()); assert not os.path.exists(self.typing), "DOS would ask: overwrite?"
        else:
            p = self.path(words[0].encode()) + ".COM"
            end = time.monotonic() + 0.05                    # while DOS loads it, the keyboard's interrupt still works
            while time.monotonic() < end:
                self.step(); self.obf = False
            if os.path.isfile(p): self.result = self.run(open(p, "rb").read())
            else: self.screen += "bad command"


PAD = {k: i for i, k in enumerate((0x70, 0x69, 0x72, 0x7A, 0x6B, 0x73, 0x74, 0x6C, 0x75, 0x7D))}
bad = 0
def check(ok, text):
    global bad
    bad += not ok; print(("ok    " if ok else "WRONG ") + text, flush=True)
def send(pc, *args, rate=780):
    r = subprocess.run([sys.executable, ROOT + "/tools/send.py", "--port", pc.port, "--rate", str(rate), *args], capture_output=True, text=True, timeout=170)
    if "-v" in sys.argv: print(r.stdout.replace("\r", "\n"), r.stderr)
    return r.returncode, r.stdout.split("\r")[-1].strip() + r.stderr.strip(), r.stdout
def same(a, b): return os.path.isfile(b) and open(a, "rb").read() == open(b, "rb").read()

random.seed(int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 1); case = sys.argv[2]; D = f"{OUT}/{case}"; subprocess.run(["rm", "-rf", D]); os.makedirs(D)
recv = ROOT + "/build/dos/RECV.COM"
FAST = dict(pace=0.00012); QUICK = 6000
if case == "install":                                    # an empty disk, the true pace
    pc = PC(D + "/c"); code, text, _ = send(pc, "--install")
    check(code == 0 and same(recv, D + "/c/RECV.COM"), "RECV.COM installed through the typed loader: " + text)
    check(os.listdir(D + "/c") == ["RECV.COM"], "nothing else is left on the disk"); check(pc.lost == 0, f"no byte came too fast ({pc.lost})")
    open(D + "/a.bin", "wb").write(bytes(range(256)) * 6 + b"\x14\x11\x7e\xe0\xe0\xf0\xf0\xfc\xfd" * 40)
    code, text, _ = send(pc, D + "/a.bin", "C:\\", "--quit")
    check(code == 0 and same(D + "/a.bin", D + "/c/A.BIN"), "a file with every byte and the awkward ones: " + text); time.sleep(0.3)
    check(pc.cmd == 0x47, f"the keyboard is as before ({pc.cmd:02x})")
else:
    pc = PC(D + "/c", **FAST, spoil=1777 if case == "spoiled" else 0, deaf=8 if case == "deaf" else 0)
    open(D + "/c/RECV.COM", "wb").write(open(recv, "rb").read())
    os.makedirs(D + "/Some Game/data files"); T = D + "/Some Game"
    for n, size in (("game.exe", 9000), ("empty.txt", 0), ("read.me.first", 700), ("data files/level one.dat", 1024), ("data files/level two.dat", 513)):
        open(f"{T}/{n}", "wb").write(random.randbytes(size))
    if case in ("tree", "spoiled", "deaf"):
        code, text, all_ = send(pc, T, "c:\\games", rate=QUICK); G = D + "/c/GAMES/SOME_GAM"
        pairs = (("game.exe", "GAME.EXE"), ("empty.txt", "EMPTY.TXT"), ("read.me.first", "READ_ME.FIR"), ("data files/level one.dat", "DATA_F~1/LEVEL_~1.DAT"), ("data files/level two.dat", "DATA_F~1/LEVEL_~2.DAT"))
        G = [os.path.join(D, "c/GAMES", x) for x in os.listdir(D + "/c/GAMES")][0] if code == 0 else G
        check(code == 0 and all(same(f"{T}/{a}", f"{G}/{b}") for a, b in pairs), f"a folder with 5 files, {case}: {all_.strip().splitlines()[-1] if all_.strip() else text}")
        if code: print(all_, text)
        if case == "tree":
            t = os.stat(T + "/game.exe"); code, text, _ = send(pc, T + "/game.exe", "C:\\GAMES", "--quit", rate=QUICK); lt = time.localtime(t.st_mtime)
            check(pc.stamp == (lt.tm_hour << 11 | lt.tm_min << 5 | lt.tm_sec // 2, lt.tm_year - 1980 << 9 | lt.tm_mon << 5 | lt.tm_mday), "with the file's date and time")
            check(code == 0 and pc.runs == ["C:\\RECV"], f"the receiver was started once: {pc.runs}")
            pc.clock = (1980, 1, 1, 0, 0, 0); code, text, _ = send(pc, "--time", "--quit", rate=QUICK); apart = time.time() - time.mktime((*pc.clock, 0, 0, -1))
            check(code == 0 and -2 < apart < 20 and "is set" in text, f"--time: {pc.clock}, {apart:.1f} s ago")
    if case == "refuse":
        os.mkdir(D + "/c/G"); open(D + "/c/G/GAME.EXE", "wb").write(b"old")
        code, text, _ = send(pc, T + "/game.exe", "C:\\G", rate=QUICK)
        check(code == 1 and "--force" in text and open(D + "/c/G/GAME.EXE", "rb").read() == b"old", "an existing file stays: " + text)
        code, text, _ = send(pc, T + "/game.exe", "C:\\G", "--force", rate=QUICK); check(code == 0 and same(T + "/game.exe", D + "/c/G/GAME.EXE"), "with --force it is replaced")
        pc.room = 3000; code, text, _ = send(pc, T + "/game.exe", "C:\\N", rate=QUICK)
        check(code == 1 and "full" in text and not os.path.exists(D + "/c/N/GAME.EXE"), "a full disk: " + text)
        code, text, _ = send(pc, T + "/nothing", "C:\\N", rate=QUICK); check(code == 1 and "not here" in text, text)
        code, text, _ = send(pc, T + "/game.exe", "games", rate=QUICK); check(code == 1 and "folder like" in text, text)
        os.write(pc.slave, b"\x76"); time.sleep(3.3); os.write(pc.slave, b"\x76"); time.sleep(1.0)
        check(getattr(pc, "result", None) == 0 and "done" in pc.screen and pc.cmd == 0x47, "Esc ends the receiver")
        os.remove(D + "/c/RECV.COM"); code, text, _ = send(pc, T + "/game.exe", "C:\\G", rate=QUICK); check(code == 1 and "--install" in text, "without RECV.COM: " + text)
    if case.startswith("get"):                           # files from the PC, through the keyboard path or the port; some answers get lost
        fast = case == "getfast"
        if fast: pc.stop = True; pc.thread.join(); pc = PC(D + "/c", **FAST, port=True, deaf=16)
        else: pc.deaf = 5
        os.mkdir(D + "/c/G"); os.mkdir(D + "/here"); shot = D + "/c/G/DOOM00.PCX"
        open(shot, "wb").write(bytes(range(256)) * 4 + random.randbytes(60_000 if fast else 3000)); open(D + "/c/G/EMPTY", "wb").close()
        code, text, _ = send(pc, "--get", "C:\\G\\DOOM00.PCX", "C:\\G\\EMPTY", D + "/here", rate=QUICK)
        check(code == 0 and same(shot, D + "/here/DOOM00.PCX") and same(D + "/c/G/EMPTY", D + "/here/EMPTY"), f"{case}: a file from the PC and an empty one: {text}")
        check(pc.ctl == (3 if fast else 0), "at the rate that it should be")
        pc.deaf = 0
        code, text, _ = send(pc, "--get", "C:\\G\\DOOM00.PCX", D + "/here", rate=QUICK); check(code == 1 and "--force" in text, "a file that is here stays: " + text)
        code, text, _ = send(pc, "--get", "C:\\G\\DOOM01.PCX", D + "/here", "--quit", rate=QUICK); time.sleep(0.3)
        check(code == 1 and "not found" in text and not os.path.exists(D + "/here/DOOM01.PCX"), "one that is not on the PC: " + text)
        check(getattr(pc, "result", None) == 0 and pc.ctl == 0, "--quit ends the receiver after an error, too")
        code, text, _ = send(pc, T + "/game.exe", "C:\\G", rate=QUICK); check(code == 0 and same(T + "/game.exe", D + "/c/G/GAME.EXE"), "sending still works after it")
        import send as tool                              # a run whose first number is the last one's: RECV.COM takes that for a repeated question
        line = tool.Line(pc.port, QUICK); tool.find(line, 2); line.ask("V", b"C:\\G\\EMPTY"); last = line.number
        line = tool.Line(pc.port, QUICK); line.number = last - 1; tool.find(line, 2)
        try: got = line.ask("V", b"C:\\G\\DOOM00.PCX", 1.0, 3)
        except tool.Failed as e: got = (str(e), "")
        check(got[0] == 0 and int(got[1][8:] or "0", 16) == os.path.getsize(shot), f"a run that starts with the last one's number gets its own answer: {got}")
if case.startswith("fast"):
    pc.stop = True; pc.thread.join(); pc = PC(D + "/c", **FAST, port=True, dull=case == "fastdull", spoil=50021 if case == "fastspoiled" else 0, deaf=16 if case == "fastspoiled" else 0)
    open(T + "/big.dat", "wb").write(random.randbytes(200_000) + b"\xfc\xfd\xfb\x76\0" * 2000)
    if case == "fastdull": os.remove(T + "/big.dat")
    code, text, all_ = send(pc, T, "c:\\", rate=QUICK); G = D + "/c/SOME_G~1"; last = all_.replace("\r", "\n").strip().splitlines()[-1]
    files = [("game.exe", "GAME.EXE"), ("empty.txt", "EMPTY.TXT"), ("data files/level one.dat", "DATA_F~1/LEVEL_~1.DAT")] + [("big.dat", "BIG.DAT")] * (case != "fastdull")
    check(code == 0 and all(same(f"{T}/{a}", f"{G}/{b}") for a, b in files), f"{case}: {last} {text if code else ''}")
    if case == "fastdull": check("slowly" in all_ and pc.ctl == 0, "without an answer at the fast rate both go back to the slow one")
    else:
        check(pc.used_port > 200_000 and pc.ctl == 3, f"{pc.used_port} bytes came through the port")
        if case == "fast":
            code, text, _ = send(pc, T + "/game.exe", "c:\\again", rate=QUICK); check(code == 0 and pc.runs == ["C:\\RECV"], "the next run finds the receiver at the fast rate")
            pc.fifo += [0xF0, 0x76]; time.sleep(0.5); check(not hasattr(pc, "result"), "Esc let go is not Esc"); pc.fifo += [0x76]; time.sleep(0.5)
            check(getattr(pc, "result", 1) == 0 and pc.ctl == 0 and pc.cmd == 0x47, "Esc ends it, and the port types again")
            code, text, _ = send(pc, T + "/game.exe", "c:\\third", "--quit", rate=QUICK); time.sleep(0.3)
            check(code == 0 and same(T + "/game.exe", D + "/c/THIRD/GAME.EXE") and pc.ctl == 0, "and it can be started again: " + text)
if hasattr(pc, "crash"): check(False, repr(pc.crash))
pc.stop = True
print(f"dos_send {case}:", "FAIL" if bad else "PASS", flush=True); os._exit(bad > 0)
