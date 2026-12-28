#!/usr/bin/env python3
"""A picture of the PC's screen, over the serial cable:  tools/shot.py [FILE.png]

SHOT.COM has to be in the PC's memory (the card's startup file loads it). The program that runs there stands still for as long as it takes: a
moment for text, a third of a second for most games, a second or two for SVGA. It works in DOS programs, not in Setup or before DOS has started; and in a game with
a DOS extender only if that one still lets DOS have the timer interrupt.

The picture is drawn here, from the VGA's registers and memory. So it has the VGA's own size, without the black borders of the 60 Hz modes:
640x400 for a game of 320x200, 720x400 for text. What a program changes in the middle of a frame does not show.
How the two talk: dos/shotcore.inc. The same port, speed and lease as tools/send.py."""
import argparse, os, shutil, struct, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CALL, HELLO, REGISTERS, SVGA = b"\xF7", b"SHOT1\n", 835, 16


class Failed(Exception):
    pass


class Registers:
    def __init__(self, b):
        self.bios_mode, self.misc = b[0], b[1]
        self.seq, self.crtc, self.gc, self.at, self.mask = b[6:11], b[11:36], b[36:45], b[45:66], b[66]
        self.palette = b[67:]
        self.dac = [tuple((v & 63) * 255 // 63 for v in b[67 + 3 * i:70 + 3 * i]) for i in range(256)]
        c = self.crtc
        self.columns = c[1] + 1
        self.lines = (c[0x12] | (c[7] >> 1 & 1) << 8 | (c[7] >> 6 & 1) << 9) + 1
        self.start = c[0xC] << 8 | c[0xD]
        self.offset = c[0x13] * 2
        self.compare = c[0x18] | (c[7] >> 4 & 1) << 8 | (c[9] >> 6 & 1) << 9
        self.height, self.twice = (c[9] & 31) + 1, c[9] >> 7
        self.graphics = self.at[0x10] & 1
        self.colours256 = self.gc[5] >> 6 & 1
        self.dots = 8 if self.graphics or self.seq[1] & 1 else 9

    def rows(self):
        """For every line of the picture: the address counter at its left edge, the line within the character, below the split?"""
        base, row, again, split = self.start + (self.crtc[8] >> 5 & 3), self.crtc[8] & 31, 0, False
        for y in range(self.lines):
            if y == self.compare:                                      # vga_render.v: this is the first line below the split
                base, row, again, split = 0, 0, 0, True
            yield base, row, split
            if self.twice and not again:
                again = 1
            else:
                again = 0
                if row + 1 >= self.height:
                    base, row = base + self.offset, 0
                else:
                    row += 1

    def address(self, counter, row):
        """Where in the planes the counter points to."""
        mode, counter = self.crtc[0x17], counter & 0xFFFF
        if self.crtc[0x14] & 0x40:
            a = counter << 2 | counter >> 14
        elif not mode & 0x40:
            a = counter << 1 | (counter >> 15 if mode & 0x20 else counter >> 13 & 1)
        else:
            a = counter
        if not mode & 1:
            a = a & ~0x2000 | (row & 1) << 13
        if not mode & 2:
            a = a & ~0x4000 | (row >> 1 & 1) << 14
        return a & 0xFFFF

    def fonts(self):
        """The offsets of the two fonts in plane 2: for characters with bit 3 of the attribute, and for the others."""
        m = self.seq[3]
        place = lambda n: (n & 3) * 0x4000 + (n >> 2) * 0x2000
        return place(m >> 2 & 3 | m >> 5 << 2 & 4), place(m & 3 | m >> 4 << 2 & 4)

    def needed(self):
        """[(plane, offset, bytes, step)] of what the picture is made of."""
        used = {self.address(base + c, row) for base, row, _ in set(self.rows()) for c in range(self.columns + 1)}
        planes, parts = (0, 1, 2, 3) if self.graphics else (0, 1), []
        step = 4 if self.crtc[0x14] & 0x40 else 1 if self.crtc[0x17] & 0x40 else 2
        for rest in range(step):
            some = sorted(a for a in used if a % step == rest)
            if not some:
                continue
            pieces, first, last = [], some[0], some[0]
            for a in some[1:] + [None]:
                if a is None or a - last > 256:
                    pieces.append((first, (last - first) // step + 1, step))
                    first = a
                last = a
            parts += pieces if len(pieces) <= 8 else [(some[0], (some[-1] - some[0]) // step + 1, step)]
        whole = [(p, *part) for p in planes for part in parts]
        return whole if self.graphics else whole + [(2, f, 0x2000, 1) for f in sorted(set(self.fonts()))]


class Svga:
    """What the display registers of the SVGA say; false if it is off."""
    def __init__(self, b):
        self.enable, self.width, self.lines, self.bits, line, column, first, _ = struct.unpack("<8H", b)
        self.deep = 2 if self.bits > 8 else 1
        self.stride, self.start = line * self.deep, (first * line + column) * self.deep

    def __bool__(self):
        return bool(self.enable & 1) and self.bits in (8, 16) and self.width > 0 and self.lines > 0

    def needed(self, lines=None):
        """[(bank, offset, bytes)] of the frame buffer, for so many lines."""
        at, end = self.start, self.start + self.stride * ((lines or self.lines) - 1) + self.width * self.deep
        while at < end:
            n = min(end - at, 0x10000 - (at & 0xFFFF))
            yield at >> 16, at & 0xFFFF, n
            at += n

    def draw(self, r, data):
        """(width, height, RGB bytes) of data, which begins at the first pixel"""
        p, out = r.palette, bytearray()
        wide = (lambda v: v) if self.enable & 0x20 else (lambda v: (v & 63) << 2 | (v & 63) >> 4)
        colour = [bytes(map(wide, p[3 * i:3 * i + 3])) for i in range(256)]
        for y in range(0, len(data) - self.width * self.deep + 1, self.stride):
            row = data[y:y + self.width * self.deep]
            if self.deep == 1:
                out += b"".join(colour[v] for v in row)
            else:
                for v, in struct.iter_unpack("<H", row):
                    out += bytes((v >> 11 << 3 | v >> 13, (v >> 5 & 63) << 2 | v >> 9 & 3, (v & 31) << 3 | v >> 2 & 7))
        return self.width, len(out) // 3 // self.width, bytes(out)


def draw(r, planes):
    """(width, height, RGB bytes)"""
    control, enabled = r.at[0x10], r.at[0x12] & 15
    if control & 0x80:
        colour = [r.dac[(r.at[0x14] & 15) << 4 | r.at[i] & 15] for i in range(16)]
    else:
        colour = [r.dac[(r.at[0x14] >> 2 & 3) << 6 | r.at[i] & 63] for i in range(16)]
    pan0 = r.at[0x13] & 15
    double = 2 if r.seq[1] & 8 else 1
    out, cache = bytearray(), {}
    cursor = -1 if r.crtc[0xA] & 0x20 else r.crtc[0xE] << 8 | r.crtc[0xF]
    high, low = r.fonts()
    for base, row, split in r.rows():
        key = base, row, split
        if key not in cache:
            line, pan = [], 0 if split and control & 0x20 else pan0
            for c in range(r.columns + 1):
                a = r.address(base + c, row)
                if not r.graphics:
                    char, attribute = planes[0][a], planes[1][a]
                    bits = planes[2][((high if attribute & 8 else low) + char * 32 + row) & 0xFFFF]
                    ninth = bits & 1 if control & 4 and 0xC0 <= char <= 0xDF else 0
                    if (base + c) & 0xFFFF == cursor and r.crtc[0xA] & 31 <= row <= r.crtc[0xB] & 31:
                        bits, ninth = 255, 1
                    front, back = attribute & 15, attribute >> 4 & (7 if control & 8 else 15)
                    line += [colour[(front if bits >> (7 - i) & 1 else back) & enabled] for i in range(8)]
                    if r.dots == 9:
                        line.append(colour[(front if ninth else back) & enabled])
                elif r.colours256:
                    for p in range(4):
                        line += [r.dac[planes[p][a]]] * 2
                elif r.gc[5] & 0x20:
                    for p in (0, 1):
                        for s in (6, 4, 2, 0):
                            v = planes[p][a] >> s & 3 | (planes[p + 2][a] >> s & 3) << 2
                            line.append(colour[v & enabled])
                else:
                    b = [planes[p][a] for p in range(4)]
                    for s in range(7, -1, -1):
                        v = (b[0] >> s & 1) | (b[1] >> s & 1) << 1 | (b[2] >> s & 1) << 2 | (b[3] >> s & 1) << 3
                        line.append(colour[v & enabled])
            if r.dots == 9:
                pan = 0 if pan >= 8 else pan + 1
            line = line[pan:pan + r.columns * r.dots]
            cache[key] = b"".join(bytes(p) * double for p in line)
        out += cache[key]
    return r.columns * r.dots * double, r.lines, bytes(out)


def sums(data):
    a = b = 0
    for x in data:
        a = a + x & 0xFFFF
        b = b + a & 0xFFFF
    return struct.pack("<HH", a, b)


def question(part):
    plane, offset, length, step = part
    return b"M" + struct.pack("<BHH", plane | step << 4, offset, length & 0xFFFF)


def frame_question(part):
    return b"B" + struct.pack("<BHH", part[0], part[1], part[2] & 0xFFFF)


class Cable:
    def __init__(self, port):
        sys.path.insert(0, os.path.join(ROOT, "tools"))
        import send
        self.line = send.Line(port, 780.0)

    def listen(self, enough, seconds):
        end = time.monotonic() + seconds
        while not enough(self.line.heard) and (left := end - time.monotonic()) > 0:
            self.line.hear(min(left, 0.2))
        return enough(self.line.heard)

    def ask(self, what, length, tries=4):
        for _ in range(tries):
            self.line.heard = b""
            self.line.put(what)
            self.listen(lambda h: len(h) >= length + 4, 0.5 + length / 100_000)
            got = self.line.heard
            if len(got) == length + 4 and sums(got[:length]) == got[length:]:
                return got[:length]
            self.line.pause(0.1)
        raise Failed("every try arrived broken")

    def shot(self):
        self.line.heard = b""
        self.line.put(CALL)
        self.line.speed(True)
        try:
            if not self.listen(lambda h: HELLO in h, 1.5):
                raise Failed("no answer: SHOT.COM is not in memory, or the program there has taken the timer and the keyboard for itself")
            self.line.put(b"G")                                        # it stops saying hello
            self.line.pause(0.05)
            r = Registers(self.ask(b"R", REGISTERS))
            try:
                svga = Svga(self.ask(b"V", SVGA, 1))
            except Failed:                                             # a SHOT.COM from before v0.3 says nothing to that
                svga = None
            if svga:
                data = b"".join(self.ask(frame_question(part), part[2]) for part in svga.needed())
                return f"SVGA with {svga.bits} bits a pixel", svga.draw(r, data)
            planes = [bytearray(65536) for _ in range(4)]
            for part in r.needed():
                plane, offset, length, step = part
                planes[plane][offset:offset + length * step:step] = self.ask(question(part), length)
            return f"mode {r.bios_mode:02X}h", draw(r, planes)
        finally:
            self.line.heard = b""
            self.line.put(b"X")
            self.listen(lambda h: b"BYE\n" in h, 0.5)
            self.line.speed(False)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("file", nargs="?", default=time.strftime("shot-%Y%m%d-%H%M%S.png"))
    p.add_argument("--port", default="/dev/ttyUSB0")
    a = p.parse_args()
    from PIL import Image
    try:
        if a.port.startswith("/dev/ttyUSB") and shutil.which("fpga-lease") and subprocess.run(["fpga-lease", "guard"]).returncode:
            raise Failed("the board is somebody else's now")
        start = time.monotonic()
        mode, (width, height, rgb) = Cable(a.port).shot()
        took = time.monotonic() - start
        Image.frombytes("RGB", (width, height), rgb).save(a.file)
        print(f"{a.file}: {width}x{height}, {mode}, the PC stood still for {took:.1f} s")
    except (Failed, OSError) as e:
        sys.exit(f"shot.py: {e}")


if __name__ == "__main__":
    main()
