#!/bin/bash
# A Bluetooth gamepad at the game port of the whole simulated board (sim/tests/pad.S). Needs sim/ulx3s.sh build. A few minutes.
set -e
cd "$(dirname "$0")/.."; D=$PWD/build/ulx3s/sim; mkdir -p $D
as --32 -I sim/tests -o $D/pad.o sim/tests/pad.S; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $D/pad.bin $D/pad.o
python3 build/open486/bios/sys/test/mkdisk.py $D/pad.bin $D/pad.img; printf '%s\n' '104 29' '20 f0' '1 29' > $D/space.txt
sim/ulx3s.sh ble_pad +ble_pad "+want=pad: PASS" +keys=$D/space.txt +sd_bin=$D/pad.img +ms=${MS:-260}
