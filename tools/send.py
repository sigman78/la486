#!/usr/bin/env python3
"""Copy files to the PC's disk over the serial cable, or from it. The PC has to be at its DOS prompt.

    tools/send.py FILE... 'C:\\GAMES\\DOOM'     files, or folders with all that is in them; the target folder is made if missing
    tools/send.py --get 'C:\\GAMES\\DOOM\\DOOM00.PCX'... FOLDER     the other way: files from the PC into a folder here
    tools/send.py --install                    put the receiver on the disk (once): types a small loader, sends RECV.COM through it
    tools/send.py --time                       set the PC's clock from this computer's. Every other run does that, too
    --force    replace files that are there    --quit    end the receiver afterwards, back to the prompt (it ends by itself after two minutes)

On the PC runs RECV.COM (dos/recv.S, dos/build.sh). It is started by typing its name, reads the bytes that the board would type as
keys, and answers through port E9h. That is slow: 0.8 KB a second, the pace of a PC's keyboard controller. A bitstream with the fast
port (rtl: host_port.v) is told to use it: 3 Mbit/s, blocks of 8 KB without the encoding below, and a CRC-32 instead of the CRC-16.
Standard library only.

A frame: FCh, type, number, length (2), data, CRC-16 (2). The keyboard path changes some bytes (it holds prefixes E0h, F0h, E1h, and
7Eh can open the disc menu), so these, FCh and FDh are sent as FDh and the byte with bit 5 flipped. The answer is a line:
~, type, number, status (0: done, else the DOS error), more, a full stop, the sum of the characters before it. "~N": the frame was broken.
A byte FBh between frames asks "are you there?"; the answer is ~H.
"""
import argparse, binascii, os, re, select, shutil, struct, subprocess, sys, termios, time, tty
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import console

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ESCAPED = {0x7E, 0xE0, 0xE1, 0xF0, 0xFC, 0xFD}
ERRORS = {2: "not found", 3: "no such folder", 4: "too many open files", 5: "refused (a folder, or read-only)", 0x50: "is there already (--force replaces it)",
          0xFF: "the disk is full", 0xFE: "RECV.COM does not know this command"}
LOADER = "C:\\LA486LDR.COM"
KEYPAD = (0x70, 0x69, 0x72, 0x7A, 0x6B, 0x73, 0x74, 0x6C, 0x75, 0x7D)


class Failed(Exception):
    pass


def crc16(data):
    crc = 0xFFFF
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = (crc << 1 ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


class Line:
    def __init__(self, port, rate, verbose=False):
        self.f = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        tty.setraw(self.f)
        t = termios.tcgetattr(self.f)
        t[4] = t[5] = termios.B115200
        termios.tcsetattr(self.f, termios.TCSANOW, t)
        termios.tcflush(self.f, termios.TCIOFLUSH)
        self.gap, self.free, self.heard, self.verbose, self.number = 1.0 / rate, 0.0, b"", verbose, int(time.time()) & 0xFF
        self.again, self.block, self.fast = 0, 512, False

    def speed(self, fast):
        """Both directions, once all is out. The PC has to be told first."""
        t = termios.tcgetattr(self.f)
        t[4] = t[5] = termios.B3000000 if fast else termios.B115200
        termios.tcsetattr(self.f, termios.TCSADRAIN, t)
        self.fast, self.free = fast, time.monotonic() + 0.01
        self.pause(0.01)
        self.heard = b""

    def hear(self, seconds):
        if select.select([self.f], [], [], max(seconds, 0))[0]:
            got = os.read(self.f, 4096)
            self.heard += got
            if self.verbose:
                sys.stderr.write(got.decode("latin-1"))

    def put(self, data):
        """Bytes no faster than the PC takes them: a few at once, and never more to catch up after a delay."""
        if self.fast:
            while data:
                if select.select([], [self.f], [], 2.0)[1]:
                    data = data[os.write(self.f, data):]
                else:
                    raise Failed("the serial port takes no more bytes")
            return
        for i in range(0, len(data), 4):
            while (now := time.monotonic()) < self.free:
                self.hear(self.free - now)
            piece = data[i:i + 4]
            os.write(self.f, piece)
            self.free = max(self.free, now) + self.gap * len(piece)

    def keys(self, keys, pause=0.03):
        for k in keys:
            self.put(bytes(k))
            self.pause(pause)

    def pause(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.hear(end - time.monotonic())

    def type(self, text):
        self.keys([console.character(c) for c in text])

    def answer(self, kind, number, seconds):
        """The answer to this frame: (status, more); None: silence; False: the PC says the frame was broken."""
        end = time.monotonic() + seconds
        while True:
            # the board's own messages in between: |xx| disk command, [xx] POST code, {xx} (xx) <xx> keyboard controller
            text = re.sub(rb"\|[0-9a-f]{2}\||\[[0-9a-f]{2}\]|\{[0-9a-f]{2}\}|\([0-9a-f]{2}\)|<[0-9a-f]{2}>|<U[0-9A-F]{14}>", b"", self.heard)
            for m in re.finditer(rb"(~[A-Z?][0-9A-F]{2}([0-9A-F]{2})([0-9A-F]*)\.)([0-9A-F]{2})\n", text):
                if m[1][1:4] == b"%c%02X" % (kind, number) and sum(m[1]) & 255 == int(m[4], 16):
                    return int(m[2], 16), m[3].decode()
            if b"~N\n" in text:
                return False
            left = end - time.monotonic()
            if left <= 0:
                return None
            self.hear(min(left, 0.2))

    def ask(self, kind, data=b"", seconds=3.0, tries=8):
        kind = ord(kind)
        self.number = (self.number + 1) & 0xFF
        body = struct.pack("<BBH", kind, self.number, len(data)) + data
        fast = b"\xFC" + body + struct.pack("<I", binascii.crc32(body))
        body += struct.pack("<H", crc16(body))
        wire = fast if self.fast else b"\xFC" + b"".join(bytes([0xFD, b ^ 0x20]) if b in ESCAPED else bytes([b]) for b in body)
        for n in range(tries):
            self.heard = b""
            self.put(wire)
            got = self.answer(kind, self.number, max(self.free - time.monotonic(), 0) + seconds)
            if got:
                return got
            self.again += n + 1 < tries
        raise Failed("the PC does not answer" if got is None else "every try arrived broken")

    def do(self, what, kind, data=b"", seconds=3.0, fine=(0,), tries=8):
        status, more = self.ask(kind, data, seconds, tries)
        if status not in fine:
            raise Failed(f"{what}: {ERRORS.get(status, f'DOS error {status}')}")
        return more


def dos_name(name, taken):
    """A name of 8 + 3 characters, as DOS takes it."""
    stem, dot, ext = name.upper().rpartition(".") if "." in name.lstrip(".") else (name.upper(), "", "")
    clean = lambda s: re.sub(r"[^A-Z0-9!#$%&'()@^_`{}~-]", "_", s)
    short, ext = clean(stem.replace(".", "_") or "_"), clean(ext)[:3]
    result, n = (short[:8] + ("." + ext if ext else "")), 1
    while result in taken or (n == 1 and len(short) > 8):
        result = short[:7 - len(str(n))] + f"~{n}" + ("." + ext if ext else "")
        n += 1
    taken.add(result)
    return result


def collect(sources, target):
    """What there is to do: folders to make, and (file here, path there)."""
    folders, files, target = [], [], target.rstrip("\\")
    if not re.fullmatch(r"[A-Za-z]:(\\[^\\/:*?\"<>|]+)*", target):
        raise Failed(f"the target has to be a folder like 'C:\\GAMES\\NEW', not {target!r}")
    parts = target.split("\\")
    folders += ["\\".join(parts[:i]) for i in range(2, len(parts) + 1)]

    def add(path, there, taken):
        name = dos_name(os.path.basename(os.path.abspath(path)), taken)
        if name != os.path.basename(os.path.abspath(path)).upper():
            print(f"{path} will be {there}\\{name}")
        if os.path.isdir(path):
            folders.append(f"{there}\\{name}")
            inside = set()
            for f in sorted(os.listdir(path)):
                add(os.path.join(path, f), f"{there}\\{name}", inside)
        else:
            files.append((path, f"{there}\\{name}"))
    taken = set()
    for s in sources:
        if not os.path.exists(s):
            raise Failed(f"{s}: not here")
        add(s, target.upper(), taken)
    if any(len(f) > 63 for f in folders):
        raise Failed("a folder's path is too long for DOS")
    return folders, files


def send_file(line, path, there, force):
    data, t = open(path, "rb").read(), time.localtime(os.stat(path).st_mtime)
    start = time.monotonic()
    line.do(there, "O", bytes([force]) + there.encode("ascii"))
    try:
        for at in range(0, len(data), line.block):
            line.do(there, "W", data[at:at + line.block], 4.0)
            done, s = at + len(data[at:at + line.block]), time.monotonic() - start
            print(f"\r{there}: {done * 100 // len(data)} %, {done / s / 1000:.2f} KB/s, {(len(data) - done) * s / done:.0f} s left   ", end="", flush=True)
        year = max(t.tm_year, 1980) - 1980
        line.do(there, "C", struct.pack("<HH", t.tm_hour << 11 | t.tm_min << 5 | t.tm_sec // 2, year << 9 | t.tm_mon << 5 | t.tm_mday), 15.0)
        told = line.do(there, "V", there.encode("ascii"), 30.0 + len(data) / 100_000)
        if told != f"{binascii.crc32(data):08X}{len(data):08X}":
            raise Failed(f"{there}: the disk has something else than what was sent")
    except (Failed, KeyboardInterrupt):
        try:                                            # no half files
            line.do("", "C", bytes(4), 5.0, range(256)); line.do("", "K", there.encode("ascii"), 5.0, range(256))
        except Failed:
            pass
        raise
    print(f"\r{there}: {len(data)} bytes in {time.monotonic() - start:.0f} s, read back and compared" + " " * 24)


def get_file(line, there, folder, force):
    path = os.path.join(folder, there.replace("/", "\\").split("\\")[-1])
    if os.path.exists(path) and not force:
        raise Failed(f"{path} is there already (--force replaces it)")
    start = time.monotonic()
    told = line.do(there, "V", there.encode("ascii"), 60.0)
    size, data = int(told[8:], 16), b""
    while len(data) < size:
        status, piece = line.ask("R", struct.pack("<I", len(data)) + there.encode("ascii"))
        if status == 0xFE:
            raise Failed("the RECV.COM on the PC cannot send files yet. Replace it: send.py --install --quit")
        if status or not piece:
            raise Failed(f"{there}: {ERRORS.get(status, f'DOS error {status}') if status else 'shorter than it was'}")
        data += bytes.fromhex(piece)
        print(f"\r{there}: {len(data) * 100 // size} %   ", end="", flush=True)
    if told != f"{binascii.crc32(data):08X}{len(data):08X}":
        raise Failed(f"{there}: what arrived is not what is on the disk")
    with open(path, "wb") as f:
        f.write(data)
    print(f"\r{there}: {size} bytes in {time.monotonic() - start:.0f} s, compared, now {path}")


def hello(line, tries=1):
    """Is RECV.COM running? One byte that is no key: whatever else runs there does not notice it."""
    for _ in range(tries):
        line.heard = b""
        line.put(b"\xFB")
        if got := line.answer(ord("H"), 0, 0.5):
            line.block = min(8192 if line.fast else 512, int(got[1][2:6], 16))
            return True
    return False


def find(line, tries):
    """RECV.COM as it is at the start, or as a run before this one left it."""
    if not hello(line, tries):
        line.speed(True)
        if not hello(line, 2):
            line.speed(False)
            return False
    # A number that it has just seen is a repeated question to it: it answers as before and does nothing. The run before this one may
    # have ended with the number that this one starts with. "S" is no command, it only makes a number of ours the last one.
    for _ in range(2):
        try:
            line.ask("S", seconds=0.5, tries=2)
            break
        except Failed:
            line.number += 1
    line.again = 0
    return True


def set_time(line):
    """DOS's clock, and through it the PC's. A RECV.COM from before this says that it does not know it: then not."""
    t = time.localtime(time.time() + 0.2)
    return line.ask("T", struct.pack("<HBBBBB", t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, min(t.tm_sec, 59)))[0]


def go_fast(line):
    if line.fast or line.ask("F", b"\x03")[0] != 0:             # a bitstream without the port says no
        return
    line.speed(True)
    if not hello(line, 3):
        print("the fast port does not answer: slowly, then")
        line.speed(False)
        line.pause(2.5)                                         # by then the PC has given it up too
        if not hello(line, 4):
            raise Failed("the PC does not answer any more")


def typed_byte(b):
    """The keys that put this byte into a line of DOS: its character, or its number on the keypad with Alt held."""
    if keys := console.character(chr(b)) if 32 <= b < 127 else []:
        return [keys]
    return [[0x11]] + [[KEYPAD[int(d)], 0xF0, KEYPAD[int(d)]] for d in str(b)] + [[0xF0, 0x11]]


def install(line):
    """Without RECV.COM on the disk: type the first stage, let it fetch the second one, which is RECV.COM."""
    print("typing the loader")
    line.type("\n")
    for text in (f"del {LOADER}\n", f"copy con {LOADER}\n"):  # first away with an old one, or DOS asks whether to replace it
        line.type(text)
        line.pause(1.0)
    for b in open(f"{ROOT}/build/dos/loader1.bin", "rb").read():
        line.keys(typed_byte(b))
    line.keys([console.press(console.NAMED["F6"]), console.character("\n")])
    line.pause(1.5)
    line.type(LOADER.removesuffix(".COM") + "\n")
    line.pause(1.5)
    stage = open(f"{ROOT}/build/dos/loader2.bin", "rb").read()
    image = open(f"{ROOT}/build/dos/RECV.COM", "rb").read()
    stage += struct.pack("<H", sum(image) & 0xFFFF)
    print(f"sending RECV.COM to memory, {2 * len(stage) * line.gap:.0f} s")
    line.heard = b""
    wire = bytearray()
    for b in stage:
        wire += bytes([0x60 | (b >> 4 ^ 4), 0x40 | b & 15])
    wire[-2:] = [wire[-2] ^ 4, wire[-1] & 15]                    # the last one
    line.put(bytes(wire))
    line.pause(max(line.free - time.monotonic(), 0) + 0.5)
    if not hello(line, 3):
        line.type("\x1b")
        raise Failed("the loader did not start RECV.COM" + (", its bytes arrived broken: try again" if b"!" in line.heard else ". Is the PC at its DOS prompt?"))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", nargs="*", metavar="FILE... TARGET")
    p.add_argument("--install", action="store_true")
    p.add_argument("--get", action="store_true")
    p.add_argument("--force", action="store_true")
    p.add_argument("--quit", action="store_true")
    p.add_argument("--time", action="store_true")
    p.add_argument("--port", default="/dev/ttyUSB0")
    p.add_argument("--rate", type=float, default=780.0, help="bytes a second")
    p.add_argument("--slow", action="store_true", help="not through the fast port")
    p.add_argument("--verbose", action="store_true")
    a = p.parse_args()
    if len(a.what) == 1 or not (a.what or a.install or a.quit or a.time):
        p.error("files and a target folder, or --install")
    if a.get and (a.install or not a.what or not os.path.isdir(a.what[-1])):
        p.error("--get takes files on the PC and a folder here")
    line, there_it_is = None, False
    try:
        folders, files = collect(a.what[:-1], a.what[-1]) if a.what and not a.get else ([], [])
        # fpga-lease, where it is installed, hands a board that several people or programs share to one of them at a time
        if a.port.startswith("/dev/ttyUSB") and shutil.which("fpga-lease") and subprocess.run(["fpga-lease", "guard"]).returncode:
            raise Failed("the board is somebody else's now")
        line = Line(a.port, a.rate, a.verbose)
        if a.install:
            if not find(line, 2):
                install(line)
            send_file(line, f"{ROOT}/build/dos/RECV.COM", "C:\\RECV.COM", True)
            line.do(LOADER, "K", LOADER.encode("ascii"), 5.0, range(256))
        elif not find(line, 2):
            line.pause(0.3)
            line.type("\nc:\\recv\n")
            line.pause(1.0)
            if not hello(line, 4):
                raise Failed("no answer. Is the PC at its DOS prompt, KEYMOUSE's mouse off, and RECV.COM on its disk (--install)?")
        there_it_is = True
        status = set_time(line)
        if a.time and status:
            raise Failed(f"the clock: {ERRORS.get(status, status) if status != 0xFF else 'DOS refused the date'}" + (". Replace it: send.py --install" if status == 0xFE else ""))
        if a.time:
            print(time.strftime("the PC's clock is set: %Y-%m-%d %H:%M"))
        if a.what and not a.slow:
            go_fast(line)
        for f in folders:
            line.do(f, "M", f.encode("ascii"), fine=(0, 5, 0x50))          # 5: it is there
        for path, there in files:
            send_file(line, path, there, a.force)
        for there in a.what[:-1] if a.get else []:
            get_file(line, there, a.what[-1], a.force)
        if line.again:
            print(f"{line.again} blocks had to be sent again")
        if a.quit:
            line.ask("X", tries=2)
    except Failed as e:
        if a.quit and there_it_is:                                     # else DOS's prompt would take it for keys
            try:
                line.ask("X", seconds=1.0, tries=2)
            except Failed:
                pass
        print()
        sys.exit(f"send.py: {e}")


if __name__ == "__main__":
    main()
