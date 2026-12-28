#!/usr/bin/env python3
"""For sim/svga.sh: svga.py MODE PICTURE...   every pixel has to be the one that sim/tests/svga.S has drawn."""
import sys
from PIL import Image

deep, width, height = int(sys.argv[1], 0) >> 4 & 1, 640, 480


def pixel(x, y):
    if deep:
        v = (x * 0x41 ^ y * 0x85) & 0xFFFF
        r, g, b = v >> 11, v >> 5 & 63, v & 31
        return r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2
    v = (x ^ y) & 255
    return tuple(c << 2 | c >> 4 for c in (v >> 5 << 3, (v >> 2 & 7) << 3, (v & 3) << 4))


want, bad = [pixel(x, y) for y in range(height) for x in range(width)], 0
for name in sys.argv[2:]:
    seen = Image.open(name).convert("RGB")
    if seen.size != (width, height):
        print(f"{name}: {seen.size}"); bad += 1; continue
    data = seen.tobytes()
    wrong = [i for i, a in enumerate(want) if a != tuple(data[3 * i:3 * i + 3])]
    if wrong:
        i = wrong[0]
        print(f"{name}: {len(wrong)} wrong pixels, the first at {i % width},{i // width}: {seen.getpixel((i % width, i // width))} in place of {want[i]}"); bad += 1
print(f"{len(sys.argv) - 2 - bad} of {len(sys.argv) - 2} pictures are right")
sys.exit(bad > 0 or len(sys.argv) < 3)
