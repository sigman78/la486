"""Test of BLE.COM (dos/ble.S) against a model of the Bluetooth receiver: the CPU is unicorn's (build/dosvenv, see sim/dos_ble.sh), the ports
are ble_text.v's, DOS and the BIOS are the few functions that it uses. The menu is tested key by key, by what is on the screen. Time is counted in port accesses, so no case waits for real seconds."""
import os, struct, sys
from unicorn import *
from unicorn.x86_const import *

IMAGE = open(sys.argv[1], "rb").read()
SEG, TICK = 0x2000, 400                                         # port accesses a BIOS tick (55 ms)
HELLO = [(0, b"la486 Bluetooth receiver, version 1\r\n.\r\n")]


class Case:
    """answers: command -> [(ticks to wait, bytes)]; keys: [(tick, ASCII)]"""
    def __init__(self, tail, answers, keys=(), port=True, alive=True, old=b"", start=1000, break_at=None, early=0):
        self.tail, self.answers, self.keys, self.port, self.alive = tail, answers, sorted(keys), port, alive
        self.fifo, self.overflow, self.queue, self.line, self.got, self.lost_bytes = bytearray(old), False, [], b"", [], 0
        self.start, self.count, self.busy, self.out, self.code, self.break_at, self.handler, self.peak = start, 0, 0, b"", None, break_at, None, early

    tty, mode, shape = False, 3, 0x0607

    def now(self): return self.count // TICK

    def step(self):
        self.count += 1
        if self.busy: self.busy -= 1
        while self.queue and self.queue[0][0] <= self.now():
            for b in self.queue.pop(0)[1]:
                if len(self.fifo) < 2048: self.fifo.append(b)
                else: self.overflow = True

    def command(self, word):
        self.got.append(word)
        if word == "": self.queue = [(self.now() + t, b) for t, b in self.answers.get("", HELLO)]
        elif word == "STOP": self.queue = [(self.now(), self.answers.get("STOP", [(0, b".\r\n")])[0][1])]
        else:
            t = self.now(); self.queue = []
            for wait, b in self.answers.get(word, [(0, b"!no such command\r\n")]):
                t += wait; self.queue.append((t, b))

    def inp(self, uc, port, size, _):
        self.step()
        if not self.port: return (1 << 8 * size) - 1
        state = 0x60 | (8 if self.busy else 0) | (4 if self.overflow else 0) | (2 if self.alive else 0) | bool(self.fifo)
        if port == 0x20D and size == 1: return state
        assert port == 0x20C, f"in {port:x}"
        b = self.fifo.pop(0) if self.fifo else 0x55
        return b if size == 1 else state << 8 | b

    def outp(self, uc, port, size, value, _):
        self.step(); assert self.port, f"out {port:x} without the port"
        if port == 0x20D: self.fifo.clear(); self.overflow = False; return
        assert port == 0x20C and size == 1, f"out {port:x}"
        if self.busy: self.lost_bytes += 1; return
        self.busy = 5
        if value < 32: line, self.line = self.line, b""; self.alive and self.command(line.decode())
        else: self.line += bytes([value])

    def service(self, uc, n, _):
        R, W = uc.reg_read, uc.reg_write
        ax, bx, cx, dx = (R(r) for r in (UC_X86_REG_AX, UC_X86_REG_BX, UC_X86_REG_CX, UC_X86_REG_DX)); ah = ax >> 8
        if n == 0x10:
            if ah == 0x0F: W(UC_X86_REG_AX, 80 << 8 | self.mode); W(UC_X86_REG_BX, bx & 255)
            elif ah == 0: self.mode = ax & 255
            elif ah == 3: W(UC_X86_REG_CX, self.shape)
            else: assert ah == 1, f"int 10 {ax:x}"; self.shape = cx
        elif n == 0x16:
            self.step()
            here = self.keys and self.keys[0][0] <= self.now()
            if ah == 1:
                f = R(UC_X86_REG_EFLAGS); W(UC_X86_REG_EFLAGS, f & ~64 if here else f | 64)
                if here: W(UC_X86_REG_AX, self.keys[0][1])
            else: assert ah == 0 and here; W(UC_X86_REG_AX, self.keys.pop(0)[1])
        elif n == 0x21 and ah == 0x25: assert ax & 255 == 0x23; self.handler = dx
        elif n == 0x21 and ax == 0x4400: assert bx == 1; W(UC_X86_REG_DX, 0x80D3 if self.tty else 2)
        elif n == 0x21 and ah == 0x40:
            assert bx == 1; self.out += bytes(uc.mem_read(SEG * 16 + dx, cx)); W(UC_X86_REG_AX, cx)
            if self.break_at and self.break_at in self.out:     # Ctrl-C while DOS writes: it calls INT 23h, which returns
                self.break_at = None; sp = R(UC_X86_REG_SP)
                ip = R(UC_X86_REG_IP); uc.mem_write(SEG * 16 + sp - 6, struct.pack("<HHH", ip, SEG, R(UC_X86_REG_EFLAGS) & 0xFFFF))
                W(UC_X86_REG_SP, sp - 6); W(UC_X86_REG_IP, self.handler)
        elif n == 0x21 and ah == 0x4C: self.code = ax & 255; uc.emu_stop()
        else: raise Exception(f"int {n:x} ax {ax:x}")

    def run(self):
        uc = Uc(UC_ARCH_X86, UC_MODE_16); uc.mem_map(0, 0x110000)
        uc.mem_write(SEG * 16, os.urandom(0x10000)); uc.mem_write(SEG * 16 + 0x100, IMAGE)
        uc.mem_write(SEG * 16 + 0x80, bytes([len(self.tail)]) + self.tail.encode() + b"\r")
        for r in (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS): uc.reg_write(r, SEG)
        uc.reg_write(UC_X86_REG_SP, 0xFFFE); self.uc = uc
        uc.mem_write(0x44E, struct.pack("<H", 0x1000)); before = os.urandom(4000); uc.mem_write(0xB9000, before)      # the second page is seen
        uc.hook_add(UC_HOOK_INSN, self.inp, None, 1, 0, UC_X86_INS_IN); uc.hook_add(UC_HOOK_INSN, self.outp, None, 1, 0, UC_X86_INS_OUT)
        uc.hook_add(UC_HOOK_INTR, self.service)
        ip = 0x100
        while self.code is None and self.now() < 4000:
            self.look()
            t = self.start + self.now(); t -= 0x1800B0 if t >= 0x1800B0 else 0          # midnight
            uc.mem_write(0x46C, struct.pack("<I", t)); uc.emu_start(SEG * 16 + ip, 0, count=200); ip = uc.reg_read(UC_X86_REG_IP)
        self.restored = bytes(uc.mem_read(0xB9000, 4000)) == before and self.shape == 0x0607
        return self

    def look(self): pass


class Menu(Case):
    """The C6's firmware in small, and a user: steps are (what has to be on the screen, the key to press then)"""
    tty, pad = True, "joystick"                                 # pad None: firmware from before PAD
    def __init__(self, devices, air, steps, breaks=None, **more):
        super().__init__("", {}, **more); self.devices, self.air, self.steps, self.speed, self.job, self.done, self.waiting, self.breaks, self.found = dict(devices), air, list(steps), 4, None, 0, 0, breaks, []

    def say(self, *lines, wait=0): self.queue.append((self.now() + wait, b"".join(x.encode() + b"\r\n" for x in lines)))

    def command(self, word):
        self.got.append(word); w = word.upper().split(); job, self.job = self.job, None; self.queue = [q for q in self.queue if q[0] <= self.now()]
        if job:
            self.say("." if w == ["STOP"] and job != "PAIR" else "!Stopped.")
            if w == ["STOP"]: return
        if word == self.breaks: return
        if not w: self.say("la486 Bluetooth receiver, version 1", ".")
        elif w[0] == "LIST": self.say(*[f"{n}  {d}" for n, d in sorted(self.devices.items())] or ["No devices are paired."], ".")
        elif w[0] == "SPEED":
            if w[1:]: self.speed = int(w[1])
            self.say(f"Mouse speed {self.speed} of 7", ".")
        elif w[0] == "PAD":
            if self.pad is None: self.say("!Commands: LIST, SCAN, PAIR, FORGET, SPEED, WATCH, STOP"); return
            if w[1:]: self.pad = w[1].lower(); assert self.pad in ("keys", "joystick")
            self.say(f"Gamepad: {self.pad}", ".")
        elif w[0] == "FORGET": self.say("Forgotten: " + self.devices.pop(int(w[1])).split("  ")[-1].strip(), ".")
        elif w[0] == "SCAN":
            self.job = "SCAN"; self.found = []
            for i, d in enumerate(self.air): self.say(f"{chr(65 + i)}  {d}", wait=20 * (i + 1))
            for t in range(18, 3000, 18): self.queue.append((self.now() + t, b"\0"))
            self.queue.sort(key=lambda q: q[0])
        elif w[0] == "PAIR":
            self.job = "PAIR"; d = self.air[ord(w[1]) - 65]; name = d.split("  ")[-1]
            self.say(f"Found: {name}, -48 dBm"); self.say(f"Type 482913 on the keyboard, then Enter.", wait=10)
            for t in range(18, 60, 18): self.queue.append((self.now() + t, b"\0"))
            if "bad" in name: self.say("!Pairing failed.", wait=60); self.job = None
            elif "slow" in name: self.queue += [(self.now() + t, b"\0") for t in range(72, 3000, 18)]
            else: self.say(f"Paired: {name}, keyboard", ".", wait=60); self.job = None; self.devices[min(set(range(1, 9)) - set(self.devices))] = f"keyboard  connected          {name}"
            self.queue.sort(key=lambda q: q[0])

    def screen(self):
        raw = bytes(self.uc.mem_read(0xB9000, 4000)); rows = []
        for y in range(25):
            t = raw[y * 160:y * 160 + 160:2].decode("latin1").rstrip()
            rows.append(("> " if raw[y * 160 + 5] == 0x30 and 4 <= y < 16 else "") + t.strip())
        return rows

    def look(self):
        if not self.steps or self.keys: return
        want, key = self.steps[0]; rows = self.screen()
        if all(any(x in r for r in rows) if not x.startswith("!") else not any(x[1:] in r for r in rows) for x in want):
            self.steps.pop(0); self.done += 1; self.waiting = self.now(); self.last = rows
            if key is not None: self.keys = [(self.now(), key)]
        elif self.now() > self.waiting + 150: raise Exception(f"step {self.done}: not on the screen: {want}\n" + "\n".join(rows))


class Older(Menu): pad = None


class Itself(Menu):                                             # Select and Start were pressed on the gamepad
    def look(self):
        if self.done == 1 and self.pad == "joystick" and not getattr(self, "changed", 0): self.pad, self.changed = "keys", 1
        super().look()


UP, DOWN, INS, DEL, RIGHT, ESC, ENTER = 0x4800, 0x5000, 0x5200, 0x5300, 0x4D00, 0x011B, 0x1C0D
BUSY = [(18, b"\0")] * 6                                        # six seconds: longer than its patience
LIST = b"1  mouse     away               MX Master 4\r\n3  keyboard  connected          ProtoArc XK04\r\n"
MANY = b"".join(b"line %04d of a long answer, some forty letters\r\n" % i for i in range(200))
T = {
    "list":      (Case("", {"LIST": [(0, LIST), (0, b".\r\n")]}), 0, LIST, ["", "LIST"]),
    "typed ahead": (Case("", {"LIST": [(0, LIST), (2, b".\r\n")]}, keys=[(0, 0x3062), (1, 0x266C)]), 0, LIST, ["", "LIST"]),
    "command":   (Case("  \tforget 2", {"forget 2": [(1, b"Forgotten: X\r\n"), (0, b".\r\n")]}), 0, b"Forgotten: X\r\n", ["", "forget 2"]),
    "failure":   (Case(" pair", {"pair": [(0, b"!PAIR what?\r\n")]}), 1, b"PAIR what?\r\n", ["", "pair"]),
    "slow":      (Case(" pair keyboard", {"pair keyboard": [(0, b"Put it into pairing mode.\r\n"), *BUSY, (5, b"Type 012345 on the keyboard, then Enter.\r\nPai"), *BUSY, (1, b"red: X\r\n.\r\n")]}),
                  0, b"Put it into pairing mode.\r\nType 012345 on the keyboard, then Enter.\r\nPaired: X\r\n", ["", "pair keyboard"]),
    "esc":       (Case(" watch", {"watch": [(0, b"a\r\n"), *BUSY * 20]}, keys=[(30, 0x1E61), (40, 0x011B)]), 0, b"a\r\n", ["", "watch", "STOP"]),
    "esc twice": (Case(" scan", {"scan": BUSY * 20, "STOP": [(0, b"b\r\n.\r\n")]}, keys=[(40, 0x011B), (40, 0x011B)]), 0, b"b\r\n", ["", "scan", "STOP"]),
    "ctrl-c":    (Case(" scan", {"scan": BUSY * 20}, keys=[(20, 0x2E03)]), 0, b"", ["", "scan", "STOP"]),
    "break":     (Case(" watch", {"watch": [(0, b"a\r\n"), *BUSY * 20]}, break_at=b"a"), 0, b"a\r\n", ["", "watch", "STOP"]),
    "stopped":   (Case(" pair mouse", {"pair mouse": BUSY * 20, "STOP": [(0, b"!Stopped.\r\n")]}, keys=[(9, 0x011B)]), 1, b"Stopped.\r\n", ["", "pair mouse", "STOP"]),
    "leftovers": (Case("", {"": [(0, b"end of a line\r\n.\r\n!Stopped.\r\n"), *HELLO], "LIST": [(0, LIST + b".\r\n")]}, old=b"abc\r\n.\r\n"), 0, LIST, ["", "LIST"]),
    "silent":    (Case("", {"LIST": [(0, b"1 mouse\r\n")]}), 1, b"1 mouse\r\nThe Bluetooth receiver has gone silent.\r\n", ["", "LIST"]),
    "midnight":  (Case(" scan", {"scan": [*BUSY, (1, b".\r\n")]}, start=0x1800B0 - 40), 0, b"", ["", "scan"]),
    "no port":   (Case("", {}, port=False), 1, b"This bitstream has no ports", []),
    "no C6":     (Case("", {}, alive=False), 1, b"The Bluetooth receiver does not answer.", []),
    "other":     (Case("", {"": [(0, b"something else\r\n.\r\n")]}), 1, b"The Bluetooth receiver does not answer.", [""]),
    "help":      (Case(" /?", {}, port=False), 0, b"Bluetooth keyboards, mice and gamepads", []),
    "long line": (Case(" x", {"x": [(0, b"y" * 300 + b"\r\n.\r\n")]}), 0, b"y" * 160 + b"\r\n", ["", "x"]),
    "too much":  (Case(" x", {"x": [(0, MANY), (3, b".\r\n")]}), 1, b"(Some of the answer was lost.)\r\n", ["", "x"]),
}
bad = 0
MOUSE, PAD, KEYS = "mouse     away               MX Master 4", "gamepad   away               8BitDo Ultimate 2C Wireless", "keyboard  connected          ProtoArc XK04"
AIR = ["keyboard   -48 dBm  Example K1", "mouse      -61 dBm  a bad mouse", "mouse      -70 dBm  a slow mouse"]
THREE = {1: MOUSE, 2: PAD, 3: KEYS}
M = {
    "look and leave": (Menu(THREE, [], [(["> 1  mouse", "3  keyboard  connected", "Mouse speed 4 of 7   (4 is", "Gamepad: joystick", "A Add"], ESC)]), 0, ["", "SPEED", "PAD"]),
    "up and down": (Menu(THREE, [], [(["> 1  mouse"], UP), (["> 1  mouse"], DOWN), (["> 2  gamepad"], DOWN), (["> 3  keyboard"], DOWN), (["> 3  keyboard"], 0x1071)]), 0, None),
    "speed": (Menu(THREE, [], [(["speed 4"], ord("-")), (["speed 3"], ord("-")), (["speed 2"], ord("-")), (["speed 1"], ord("-")), (["speed 1"], ord("+")), (["speed 2"], RIGHT), (["speed 3"], ESC)]), 0, None),
    "gamepad": (Menu(THREE, [], [(["Gamepad: joystick"], ord("g")), (["Gamepad: keys", "speed 4"], ord("G")), (["Gamepad: joystick"], ord("g")), (["Gamepad: keys"], ord("a")), (["Add a device", "!Gamepad: "], ESC), (["Gamepad: keys"], ESC)]), 0, None),
    "gamepad, by itself": (Itself(THREE, [], [(["Gamepad: joystick"], None), (["Gamepad: keys"], ord("g")), (["Gamepad: joystick"], ESC)]), 0, None),
    "older firmware": (Older(THREE, [], [(["> 1", "speed 4", "!Gamepad: ", "!Commands"], ord("g")), (["> 1", "!Gamepad: ", "!Commands"], ord("+")), (["speed 5", "!Commands"], ESC)]), 0, None),
    "remove": (Menu(THREE, [], [(["> 1"], DOWN), (["> 2"], DEL), (["Remove this device?", "> 2"], ord("n")), (["!Remove this", "> 2"], ord("R")), (["Remove this device?"], ord("Y")),
                                (["Forgotten: 8BitDo", "!2  gamepad", "> 3  keyboard"], DOWN), (["!Forgotten", "> 3"], ESC)]), 0, None),
    "add": (Menu({}, AIR, [(["No devices are paired. Press A"], DEL), (["No devices", "!Remove this"], ord("a")), (["Add a device", "!paired. Press", "> A  keyboard"], ENTER), (["Type 482913", "Esc Stop"], None),
                           (["Paired: Example K1", "> 1  keyboard  connected"], ESC)]), 0, None),
    "add, fails": (Menu(THREE, AIR, [(["> 1"], DOWN), (["> 2"], INS), (["C  mouse"], DOWN), (["> B"], ENTER), (["Pairing failed.", "Add a device", "> A  keyboard"], ESC), (["Paired devices", "> 2  gamepad", "!failed"], ESC)]), 0, None),
    "add, stopped": (Menu(THREE, AIR, [(["> 1"], ord("a")), (["C  mouse"], DOWN), (["> B"], DOWN), (["> C"], ENTER), (["Type 482913"], ESC), (["Stopped.", "> A"], ord("r")), (["!Stopped.", "!A  keyboard"], None), (["> A"], 0x2E03), (["Paired devices"], ESC)]), 0, None),
    "gone": (Menu(THREE, [], [(["> 1"], ord("+"))], breaks="SPEED 5"), 1, None),
}
for name, (case, code, got) in M.items():
    try: case.run(); why = ""
    except Exception as e: why = str(e) or repr(e)
    ok = not why and case.code == code and not case.steps and case.restored and not case.lost_bytes and (got is None or case.got[:3] == got) and (code == 0) == (case.out == b"")
    if not ok: bad += 1; print("WRONG menu:", name, why, "code", case.code, "left", case.steps, "restored", getattr(case, "restored", None), case.got[-6:], case.out[:200])
if "-v" in sys.argv: print("\n".join("|" + r for r in M["add, fails"][0].last))
for name, (case, code, out, got) in T.items():
    try: case.run(); why = ""
    except Exception as e: why = repr(e)
    exact = name not in ("no port", "no C6", "other", "help", "too much")
    ok = not why and case.code == code and case.got == got and not case.lost_bytes and (case.out == out if exact else out in case.out)
    if name == "typed ahead": ok = ok and [k for _, k in case.keys] == [0x3062, 0x266C]
    if name == "too much": ok = ok and case.out.startswith(MANY[:1900])
    if not ok: bad += 1; print("WRONG", name, why, "code", case.code, "commands", case.got, "lost", case.lost_bytes, "\n   ", case.out[:400])
n = len(T) + len(M); print(f"BLE.COM: {n - bad} of {n} cases, {'FAIL' if bad else 'PASS'}"); sys.exit(bad > 0)
