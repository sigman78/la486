#!/bin/bash
# dos/recv.S -> build/dos/RECV.COM, and the two stages that bring it onto a disk without it (tools/send.py --install);
# dos/usblog.S -> USBLOG.COM (tools/usblog.py); dos/novesa.S -> NOVESA.COM; dos/keymouse.S -> KEYMOUSE.COM; dos/shot.S -> SHOT.COM (tools/shot.py);
# dos/ble.S -> BLE.COM
set -e
cd "$(dirname "$0")/.."; O=build/dos; mkdir -p $O
flat() { as --32 -o $O/$1.o dos/$1.S; ld -m elf_i386 -Ttext $2 -e ${4:-_start} --oformat binary -o $O/$3 $O/$1.o; }
flat recv 0x100 RECV.COM; flat usblog 0x100 USBLOG.COM; flat novesa 0x100 NOVESA.COM; flat keymouse 0x100 KEYMOUSE.COM; flat shot 0x100 SHOT.COM; flat ble 0x100 BLE.COM
ld -m elf_i386 -Ttext 0x100 -e _start -o $O/recv.elf $O/recv.o; END=$((0x$(nm $O/recv.elf | awk '$3 == "_end" {print $1}')))
[ $END -lt $((0xF000)) ] || { echo "RECV.COM needs too much memory: $END"; exit 1; }
flat loader1 0x100 loader1.bin 0x100; flat loader2 0x2020 loader2.bin
python3 -Ic 'import sys; b = [x for x in open(sys.argv[1], "rb").read() if x < 32 or x == 127]; sys.exit(f"loader1 has bytes that cannot be typed: {b}" if b else 0)' $O/loader1.bin
[ $(stat -c %s $O/RECV.COM) -lt $((0x1F00)) ] || { echo "RECV.COM would run into the second stage"; exit 1; }
echo "RECV.COM $(stat -c %s $O/RECV.COM) bytes ($END with its buffers), loader $(stat -c %s $O/loader1.bin), second stage $(stat -c %s $O/loader2.bin)"
