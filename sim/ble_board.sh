#!/bin/bash
# BLE.COM on the whole simulated board, with a model of the ESP32-C6 (sim/tests/ble.S). Needs sim/ulx3s.sh build. A few minutes.
set -e
cd "$(dirname "$0")/.."; D=$PWD/build/ulx3s/sim; mkdir -p $D; dos/build.sh > /dev/null
as --32 -I sim/tests -I . -o $D/ble.o sim/tests/ble.S; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $D/ble.bin $D/ble.o
[ $(stat -c %s $D/ble.bin) -le 4608 ] || { echo "the test is larger than the nine sectors that are loaded"; exit 1; }
python3 build/open486/bios/sys/test/mkdisk.py $D/ble.bin $D/ble.img; printf '%s\n' '104 29' '20 f0' '1 29' > $D/space.txt
sim/ulx3s.sh ble_text +ble_text "+want=ble: PASS" +keys=$D/space.txt +sd_bin=$D/ble.img +ms=${MS:-220} +see_from=$((${MS:-220} - 45))
