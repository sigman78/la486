#!/usr/bin/env python3
"""Talk to rtl/test/video_test.sv on the board: choose a mode, count the clocks, read what the monitor supports.
usage: video_test.py [--mode N] [--edid] [--port /dev/ttyUSB0]"""
import argparse, os, re, select, termios, time, tty

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("--port", default="/dev/ttyUSB0"); p.add_argument("--mode", type=int); p.add_argument("--edid", action="store_true")
args = p.parse_args()
port = os.open(args.port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
tty.setraw(port); m = termios.tcgetattr(port)
m[2] = (m[2] | termios.CLOCAL | termios.CREAD) & ~(termios.HUPCL | termios.CRTSCTS); m[4] = m[5] = termios.B115200
termios.tcsetattr(port, termios.TCSANOW, m); termios.tcflush(port, termios.TCIFLUSH)


def listen(seconds):
    end, data = time.monotonic() + seconds, b""
    while time.monotonic() < end:
        if select.select([port], [], [], 0.05)[0]:
            data += os.read(port, 4096)
    return data.decode("latin-1")


if args.mode is not None:
    os.write(port, b"%d" % args.mode)
    listen(1.3)                                                  # the second in which it changed counts both clocks
for mode, pix, shift, flags, sw in re.findall(r"M(\d) P(\w{6}) S(\w{6}) (\w) (\w)", listen(2.2))[-1:]:
    f = int(flags, 16)
    print(f"mode {mode}: pixel clock {int(pix, 16) * 16 / 1e6:.3f} MHz, shift clock {int(shift, 16) * 32 / 1e6:.3f} MHz, "
          f"28 MHz pair {'on' if f & 4 else 'off'}, PLLs locked: {bool(f & 2)}, {bool(f & 1)}{', EDID refused' if f & 8 else ''}")
    print("switches:", ", ".join(f"{i + 1} {'on' if int(sw, 16) >> i & 1 else 'off'}" for i in range(4)))
if args.edid:
    os.write(port, b"e")
    e = bytes(int(x, 16) for x in re.findall(r"\b([0-9A-F]{2})\b(?= |\r)", listen(1.6)))
    print(f"{len(e)} bytes"); print("\n".join(e[i:i + 16].hex(" ") for i in range(0, len(e), 16)))
    if len(e) >= 128 and e[:8] == bytes.fromhex("00ffffffffffff00") and sum(e[:128]) % 256 == 0:
        names = ["720x400@70", "720x400@88", "640x480@60", "640x480@67", "640x480@72", "640x480@75", "800x600@56", "800x600@60",
                 "800x600@72", "800x600@75", "832x624@75", "1024x768i@87", "1024x768@60", "1024x768@70", "1024x768@75", "1280x1024@75"]
        bits = e[35] << 8 | e[36]
        print("claims:", ", ".join(n for i, n in enumerate(names) if bits >> 15 - i & 1))
        for d in (e[54 + 18 * i:72 + 18 * i] for i in range(4)):
            if d[0] or d[1]:
                w, h = d[2] | (d[4] & 0xF0) << 4, d[5] | (d[7] & 0xF0) << 4
                clk = (d[0] | d[1] << 8) / 100
                print(f"timing: {w}x{h}, {clk} MHz, {clk * 1e6 / (w + d[3] + (d[4] & 15) * 256) / (h + d[6] + (d[7] & 15) * 256):.1f} Hz")
            elif d[3] == 0xFD:
                print(f"limits: vertical {d[5]} to {d[6]} Hz, horizontal {d[7]} to {d[8]} kHz, pixel clock up to {d[9] * 10} MHz")
        for at in range(128, len(e), 128):
            x = e[at:at + 128]
            if x[0] == 2:
                print("sound over HDMI:", "yes" if x[3] & 0x40 else "no")
                i = 4
                while i < x[2]:
                    if x[i] >> 5 == 2:
                        print("TV modes:", [v & 127 for v in x[i + 1:i + 1 + (x[i] & 31)]])
                    if x[i] >> 5 == 1:
                        for j in range(i + 1, i + 1 + (x[i] & 31), 3):
                            if x[j] >> 3 & 15 == 1:
                                rates = [r for n, r in enumerate((32, 44.1, 48, 88.2, 96, 176.4, 192)) if x[j + 1] >> n & 1]
                                print(f"  uncompressed, {(x[j] & 7) + 1} channels, kHz {rates}, bits {[b for n, b in enumerate((16, 20, 24)) if x[j + 2] >> n & 1]}")
                    i += 1 + (x[i] & 31)
    else:
        print("no valid EDID")
os.close(port)
