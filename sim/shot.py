#!/usr/bin/env python3
"""For sim/shot.sh: `ask FILE LENGTH STEP [FONT]` writes the questions, `ask FILE svga BYTES [LINES]` those for 640x480 with so many bytes a pixel; `check FOLDER QUESTIONS` draws the answers with tools/shot.py and compares with
what the model of the monitor got."""
import glob, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import shot
from PIL import Image


def parts(data):
    at = 2
    while data[at:at + 1] == b"M":
        plane, step, offset, length = data[at + 1] & 15, data[at + 1] >> 4, data[at + 2] | data[at + 3] << 8, data[at + 4] | data[at + 5] << 8
        yield plane, offset, length or 65536, step
        at += 6


def svga_of(deep, lines, first=0):
    s = shot.Svga(shot.struct.pack("<8H", 1, 640, lines, 8 * deep, 640, 0, first, 0))
    return b"GRV" + b"".join(map(shot.frame_question, s.needed())) + b"X"


if sys.argv[1] == "ask" and sys.argv[3] == "svga":
    open(sys.argv[2], "wb").write(svga_of(int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])))
    sys.exit()
if sys.argv[1] == "ask":
    length, step = int(sys.argv[3], 0), int(sys.argv[4])
    pieces = [(p, 0, length, step) for p in range(4)] if len(sys.argv) < 6 else [(0, 0, length, step), (1, 0, length, step), (2, 0, 8192, 1)]
    open(sys.argv[2], "wb").write(b"GR" + b"".join(map(shot.question, pieces)) + b"X")
    sys.exit()
folder, asked = sys.argv[2], open(sys.argv[3], "rb").read()
got = open(f"{folder}/answers.bin", "rb").read()
start = got.rindex(shot.HELLO, 0, 4000) + len(shot.HELLO)


def take(length):
    global start
    data, check = got[start:start + length], got[start + length:start + length + 4]
    assert len(data) == length and shot.sums(data) == check, f"broken at {start}: {len(got)} bytes in all"
    start += length + 4
    return data


if asked[2:3] == b"V":                                                  # the upper lines only: each byte costs time here
    r, s, data, at = shot.Registers(take(shot.REGISTERS)), shot.Svga(take(shot.SVGA)), b"", 3
    while asked[at:at + 1] == b"B":
        data += take((asked[at + 4] | asked[at + 5] << 8) or 65536)
        at += 6
    lines = len(data) // s.stride
    assert s and got[start:].startswith(b"BYE\n") and asked == svga_of(s.deep, lines, s.start // s.stride), (vars(s), lines)
    mine = Image.frombytes("RGB", (s.width, lines), s.draw(r, data)[2])
    seen = Image.open(max(glob.glob(f"{folder}/at_*.png"), key=lambda f: int(f.split("_")[-1][:-4]))).convert("RGB")
    mine.save(f"{folder}/mine.png")
    wrong = sum(p != q for p, q in zip(mine.getdata(), seen.crop((0, 0, s.width, lines)).getdata()))
    print(f"{s.width}x{s.lines}, {s.bits} bits a pixel, {lines} lines compared, {wrong} pixels differ")
    sys.exit(wrong > 0 or seen.size != (s.width, s.lines))
r, planes, have = shot.Registers(take(shot.REGISTERS)), [bytearray(65536) for _ in range(4)], [set() for _ in range(4)]
for plane, offset, length, step in parts(asked):
    planes[plane][offset:offset + length * step:step] = take(length)[:len(range(offset, 65536, step))]
    have[plane].update(range(offset, offset + length * step, step))
assert got[start:] .startswith(b"BYE\n"), got[start:start + 20]
for plane, offset, length, step in r.needed():
    # one more character than is seen, for the panning: it may lie outside of what this test asked for
    assert length <= 65536 and len(set(range(offset, offset + length * step, step)) - have[plane]) <= 8, f"needs {plane} {offset:x} {length:x}"
width, height, rgb = shot.draw(r, planes)
mine = Image.frombytes("RGB", (width, height), rgb)
# the last one: from the middle of the answers, so it also shows that taking the picture does not disturb the screen
seen = Image.open(max(glob.glob(f"{folder}/at_*.png"), key=lambda f: int(f.split("_")[-1][:-4]))).convert("RGB")
mine.save(f"{folder}/mine.png")
top = (seen.height - height) // 2
part = seen.crop((0, top, width, top + height))
# the cursor blinks, and may have been dark on the monitor: its cell does not count
cell = (r.crtc[0xE] << 8 | r.crtc[0xF]) - r.start
blink = set() if r.graphics else {(cell % r.offset * r.dots + x, cell // r.offset * r.height + y) for x in range(r.dots) for y in range(r.crtc[0xA] & 31, (r.crtc[0xB] & 31) + 1)}
wrong = sum(max(abs(a - b) for a, b in zip(p, q)) > 4 and (i % width, i // width) not in blink for i, (p, q) in enumerate(zip(mine.getdata(), part.getdata())))
black = sum(max(p) > 0 for p in seen.crop((0, 0, seen.width, top)).getdata())
asks = sum(p[2] for p in r.needed())
print(f"{width}x{height} of {seen.width}x{seen.height}, asks for {asks} bytes, {wrong} pixels differ" + (f", {black} not black above" if black else ""))
sys.exit(wrong > 0 or black > 0 or width != seen.width)
