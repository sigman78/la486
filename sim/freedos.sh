#!/bin/bash
# Boot FreeDOS 1.3 to its prompt and type "ver" and "mem" there, over the serial keyboard. About 12 minutes.
#   usage: freedos.sh FD13LITE.img    (from FD13-LiteUSB.zip, https://www.freedos.org/download/)
# The result is a picture: build/sim/run_freedos/frame_160000000.png shows the memory table and a new prompt.
set -e
IMG=$(realpath "$1"); cd "$(dirname "$0")/.."; O=build/sim/freedos; mkdir -p $O
python3 -I - "$IMG" $O <<'P'
import struct, sys
d = bytearray(open(sys.argv[1], 'rb').read()); out = sys.argv[2]
# A startup file of four lines: the original looks for CD drives, which takes minutes here. It is overwritten in place and
# shortened in its directory entry (FAT16, first partition).
new = b'@echo off\r\nSET PATH=C:\\FREEDOS\\BIN\r\nPROMPT $p$g\r\necho short startup file\r\n'
part = struct.unpack_from('<I', d, 0x1be + 8)[0] * 512
bps, spc, res, fats, root, _, _, spf = struct.unpack_from('<HBHBHHBH', d, part + 11)
dirs = part + (res + fats * spf) * bps
e = next(i for i in range(dirs, dirs + root * 32, 32) if d[i:i + 11] == b'FDAUTO  BAT')
cluster, size = struct.unpack_from('<HI', d, e + 26)
at = dirs + root * 32 + (cluster - 2) * spc * bps
assert d[at:at + 9].lower() == b'@echo off' and size >= len(new), 'not the FreeDOS 1.3 LiteUSB image?'
d[at:at + size] = new.ljust(size, b'\0'); struct.pack_into('<I', d, e + 28, len(new))
open(out + '/short.img', 'wb').write(d)
# "<clocks to wait> <scan code>": the space bar at the BIOS's start screen, then the two commands
code = {'m': '3a', 'e': '24', 'v': '2a', 'r': '2d', '\n': '5a'}
keys = ['0 00', '20000 29', '20000 f0', '0 29']; wait = 108_000_000
for c in 'ver\nmem\n':
    keys += [f'{wait} {code[c]}', '200000 f0', f'0 {code[c]}']; wait = 8_000_000 if c == '\n' else 200_000
open(out + '/keys.txt', 'w').write('\n'.join(keys) + '\n')
P
NAME=freedos sim/run.sh $O/short.img 65,16,63 +keys=$PWD/$O/keys.txt +capture_every=20000000 +max_cycles=161000000
