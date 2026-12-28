#!/bin/bash
# dos/keymouse.S with the real BIOS, keyboard controller and clock chip: sim/tests/keymouse.S, its seven parts at once. About a minute.
# BOARD=1: part 8 instead, on the whole board (needs sim/ulx3s.sh build): a USB keyboard's keys, at the pace of the real keyboard controller. Four minutes.
cd "$(dirname "$0")/.."; dos/build.sh > /dev/null || exit 1
if [ -n "$BOARD" ]; then O=build/ulx3s/sim/keymouse; mkdir -p $O; W=build/open486
  printf '103 29\n1 F0\n1 29\n' > $O/key.txt; printf '260 00 2C\n0 00 1B\n0 00 06\n0 02 4F\n' > $O/usb.txt        # Space, X, C, Shift+right
  as --32 --defsym PART=8 -I sim/tests -o $O/t.o sim/tests/keymouse.S && ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $O/t.bin $O/t.o &&
  python3 $W/bios/sys/test/mkdisk.py $O/t.bin $O/t.img || exit 1
  # (the pictures do not matter here, but the testbench wants whole ones)
  sim/ulx3s.sh keymouse +sd_bin=$PWD/$O/t.img +keys=$PWD/$O/key.txt +usb_keys=$PWD/$O/usb.txt +want=PASS +ms=390 +see_from=320 > $O/out.txt 2>&1; bad=$?
  grep -a 'FAIL at' build/ulx3s/sim/run_keymouse/console.txt; [ $bad = 0 ] && echo "keymouse on the board: PASS" || tail -7 $O/out.txt; exit $bad
fi
for p in 1 2 3 4 5 6 7; do PART=$p NAME=keymouse$p sim/run.sh keymouse +max_cycles=${MAX:-25000000} & J="$J $!"; done
bad=0; for j in $J; do wait $j || bad=1; done
for p in 1 2 3 4 5 6 7; do grep -a 'FAIL at' build/sim/run_keymouse$p/console.txt; done; [ $bad = 0 ] && echo "keymouse: PASS"; exit $bad
