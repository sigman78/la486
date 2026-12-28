#!/bin/bash
# Which of the video modes that programs make themselves reach the monitor, and at what rate: sim/tests/vgamodes.S on the whole board,
# ten runs at once. The pictures: build/ulx3s/sim/run_vga_NAME/*.png. HZ70=1: with the VGA's own rates (switch 1 on).
# Needs sim/ulx3s.sh build. A minute or two.
cd "$(dirname "$0")/.."; O=build/ulx3s/sim/vga; mkdir -p $O; W=build/open486; MS=${MS:-205}
echo "103 29" > $O/key.txt; echo "1 F0" >> $O/key.txt; echo "1 29" >> $O/key.txt        # a key ends the BIOS's start screen
one() { local n=$1 m=$2; shift 2; local d=""; for x in "$@"; do d="$d --defsym $x"; done
  as --32 -I sim/tests --defsym MODE=$m $d -o $O/$n.o sim/tests/vgamodes.S && ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $O/$n.bin $O/$n.o &&
  python3 $W/bios/sys/test/mkdisk.py $O/$n.bin $O/$n.img && sim/ulx3s.sh vga_$n +sd_bin=$PWD/$O/$n.img +keys=$PWD/$O/key.txt +want=drawn +ms=$MS +see_from=$((MS - 60)) ${HZ70:++hz70} > $O/$n.txt 2>&1
  printf '%-10s %s  %s\n' $n "$(grep -a '^\[dvi\].* in ' $O/$n.txt | tail -1)" "$(grep -a -o 'Wanted text.*\|RESULT.*' $O/$n.txt | tr '\n' ' ')"; }
one 320x200 1 W=320 H=200 & one 320x240 2 W=320 H=240 MISC=0xE3 & one 320x400 3 W=320 H=400 & one 320x480 4 W=320 H=480 MISC=0xE3 &
one 360x480 5 W=360 H=480 MISC=0xE7 & one 360x240 6 W=360 H=240 MISC=0xE7 & one 256x256 7 W=256 H=256 MISC=0xE3 &
one split 8 W=320 H=200 & one 160x100 9 & one bars 10 & wait
