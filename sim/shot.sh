#!/bin/bash
# Screenshots over the cable: dos/shotcore.inc answers the questions of tools/shot.py on the whole board, in the BIOS's modes and in those of
# sim/tests/vgamodes.S and svga.S; what tools/shot.py draws from the answers has to be what the monitor got, pixel by pixel. 14 runs at once.
# The pictures: build/ulx3s/sim/run_shot_NAME/mine.png. Needs sim/ulx3s.sh build. A few minutes.
cd "$(dirname "$0")/.."; O=build/ulx3s/sim/shot; mkdir -p $O; W=build/open486; F=0
echo "103 29" > $O/key.txt; echo "1 F0" >> $O/key.txt; echo "1 29" >> $O/key.txt
one() { local n=$1 m=$2 ask=$3 s=vgamodes; shift 3; [[ $ask != svga* ]] || s=svga; local d=""; for x in "$@"; do d="$d --defsym $x"; done
  as --32 -I sim/tests -I . --defsym SHOT=1 --defsym MODE=$m $d -o $O/$n.o sim/tests/$s.S && ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $O/$n.bin $O/$n.o &&
  python3 $W/bios/sys/test/mkdisk.py $O/$n.bin $O/$n.img && python3 -I sim/shot.py ask $O/$n.ask $ask || return 1
  sim/ulx3s.sh shot_$n +sd_bin=$PWD/$O/$n.img +keys=$PWD/$O/key.txt +want=drawn +shot=$PWD/$O/$n.ask +ms=600 +see_from=130 +every=10 > $O/$n.txt 2>&1
  grep -aq 'questions are answered' $O/$n.txt || { echo "$n: FAIL, no answer: $(tail -1 $O/$n.txt)"; return 1; }
  local r; r=$(python3 -I sim/shot.py check build/ulx3s/sim/run_shot_$n $O/$n.ask 2>&1); local ok=$?; echo "$n: $([ $ok = 0 ] && echo PASS || echo FAIL) $(echo "$r" | tail -1)"; return $ok; }
[ $# = 0 ] || ONLY=" $* "                      # shot.sh NAME...: only these
P=(); r() { [ -n "$ONLY" ] && [[ "$ONLY" != *" $1 "* ]] || { one "$@" & P+=($!); }; }
r text 0 "2050 2 font" BIOSMODE=3; r cga 0 "8192 2" BIOSMODE=4; r ega 0 "8100 1" BIOSMODE=0x0D; r vga16 0 "38500 1" BIOSMODE=0x12; r mode13 0 "16010 4" BIOSMODE=0x13
r 320x200 1 "16100 1" W=320 H=200; r 320x240 2 "19300 1" W=320 H=240 MISC=0xE3; r 360x480 5 "43300 1" W=360 H=480 MISC=0xE7
r svga 0x8101 "svga 1 110 0"; r svga_flip 0xC101 "svga 1 40 480" FLIP=1; r svga_deep 0xC111 "svga 2 60 0"
r 256x256 7 "16384 4" W=256 H=256 MISC=0xE3; r split 8 "30000 1" W=320 H=200; r 160x100 9 "16100 2 font"
for p in ${P[@]}; do wait $p || F=1; done
[ $F = 0 ] && echo "RESULT: PASS" || { echo "RESULT: FAIL"; exit 1; }
