#!/bin/bash
# The VESA modes of 640x480 on the whole board: sim/tests/svga.S draws, reads back and then keeps the memory busy; every pixel that the monitor gets has
# to be right (sim/svga.py). Nine runs at once, or only those that are named. The pictures: build/ulx3s/sim/run_svga_NAME/*.png. Needs sim/ulx3s.sh build.
cd "$(dirname "$0")/.."; O=build/ulx3s/sim/svga; mkdir -p $O; W=build/open486; F=0
echo "103 29" > $O/key.txt; echo "1 F0" >> $O/key.txt; echo "1 29" >> $O/key.txt        # a key ends the BIOS's start screen
[ $# = 0 ] || ONLY=" $* "                                                            # svga.sh NAME...: only these
one() { local n=$1 m=$2 ms=$3; shift 3; local d="" r=build/ulx3s/sim/run_svga_$n p; for x in "$@"; do d="$d --defsym $x"; done
  as --32 -I sim/tests --defsym MODE=$m $d -o $O/$n.o sim/tests/svga.S && ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $O/$n.bin $O/$n.o &&
  python3 $W/bios/sys/test/mkdisk.py $O/$n.bin $O/$n.img || return 1
  sim/ulx3s.sh svga_$n +sd_bin=$PWD/$O/$n.img +keys=$PWD/$O/key.txt +want=drawn +ms=$ms +see_from=$((ms - 86)) +every=17 > $O/$n.txt 2>&1
  grep -aq 'RESULT: PASS' $O/$n.txt || { echo "$n: FAIL $(grep -a -h 'FAIL' $r/console.txt $O/$n.txt | head -2 | tr '\n' ' ')"; return 1; }
  [ $n != text ] || { echo "$n: PASS, look at $(ls $r/*.png | tail -1)"; return 0; }
  # (the first picture is not whole: the monitor is switched on in the middle of it. 86 ms are enough for it and three whole ones, at any CPU clock)
  p=$(python3 -I sim/svga.py $m $(ls -v $r/at_*.png | tail -3)); local ok=$?; echo "$n: $([ $ok = 0 ] && echo PASS || echo FAIL) $(echo "$p" | tail -2 | tr '\n' ' ')"; return $ok; }
P=(); r() { [ -n "$ONLY" ] && [[ "$ONLY" != *" $1 "* ]] || { one "$@" & P+=($!); }; }
r 256 0x8101 ${MS:-330}; r 256_lfb 0xC101 ${MS:-330}; r 256_flip 0x8101 ${MS:-330} FLIP=1; r 256_clear 0x0101 ${MS:-330}
r 256_pm 0x8101 ${MS:-330} FLIP=1 PM=1; r 65536_pm 0x8111 ${MS:-380} FLIP=1 PM=1
r 65536 0x8111 ${MS:-380}; r 65536_lfb 0xC111 ${MS:-380}; r text 0x8101 ${MS:-330} TEXT=1
for p in ${P[@]}; do wait $p || F=1; done
[ $F = 0 ] && echo "RESULT: PASS" || { echo "RESULT: FAIL"; exit 1; }
