#!/bin/bash
# The clock chip and the settings in the flash, on the whole board (sim/tests/hwclock.S, bios/sys/hwclock.S, flash_nv.v): five runs at
# once, then one that needs what the first of them left in the flash. Needs sim/ulx3s.sh build. A few minutes.
cd "$(dirname "$0")/.."; O=build/ulx3s/sim/hwclock; mkdir -p $O; W=build/open486; P=$PWD/$O
for v in SET KEEP; do as --32 -I sim/tests --defsym $v=1 -o $O/$v.o sim/tests/hwclock.S && ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $O/$v.bin $O/$v.o &&
  python3 $W/bios/sys/test/mkdisk.py $O/$v.bin $O/$v.img || exit 1; done
key() { echo "$1 29"; echo "1 F0"; echo "1 29"; }                       # ends the BIOS's start screen
key 115 > $O/key.txt; key 215 > $O/key2.txt; F=0
# NAME PROGRAM MS, what has to be in the output (! before it: what must not), plusargs
one() { local n=$1 v=$2 ms=$3 want=$4 no=$5; shift 5; sim/ulx3s.sh hc_$n +sd_bin=$P/$v.img +ms=$ms +see_from=$((ms - 20)) "$@" > $O/$n.txt 2>&1
  local c=build/ulx3s/sim/run_hc_$n; cat $c/console.txt $c/sim.log | tr -d '\r' > $O/$n.all; local ok=PASS
  while IFS= read -r l; do [ -z "$l" ] || grep -aqE "$l" $O/$n.all || { ok="FAIL (no: $l)"; }; done <<< "$want"
  [ -z "$no" ] || ! grep -aqE "$no" $O/$n.all || ok="FAIL (there: $no)"
  echo "$n: $ok"; [ "$ok" = PASS ]; }
E='\[flash\] ERROR|clocks too fast.*[1-9][0-9]* clocks'; pids=()
# the chip runs: 2031-05-06 07:08:50. INT 1Ah shows it, then sets 2027-02-28 23:59:58, which has to be in the chip
one runs SET 175 $'Clock set from the clock chip\n2031 0506 0708 5[0-9]00  done\n\\[clock\\] registers d8 59 23 [23][19] 28 02 27, 0 clocks too fast' "$E" +chip=d0080721060531 +keys=$P/key.txt & pids+=($!)
# it was never set: nothing taken from it, and setting it starts it
one fresh SET 175 $'2[0-9]{3} [0-9]{4} [0-9]{4} [0-9]{4}  done\n\\[clock\\] registers d8 59 23 [23][19] 28 02 27, 0 clocks' "Clock set from|\[flash\] program|$E" +chip=00000001010101 +keys=$P/key.txt & pids+=($!)
# nonsense in it (month 13)
one nonsense KEEP 175 ' done' "Clock set from|2031 |\[flash\] program|$E" +chip=d0080721061331 +keys=$P/key.txt & pids+=($!)
# no chip: a reset later the BIOS keeps the clock in the flash
one flash SET 275 $'Clock saved to flash\n\\[flash\\] program 1: 16 bytes at f90000\n done' "Clock set from|$E" +reset_at=110 +keys=$P/key2.txt +nv_out=$P/nv.hex & pids+=($!)
# a chip and the flash: no clock records
one both KEEP 275 $'Clock set from the clock chip\n2031 0506 0708' "Clock saved|\[flash\] program|$E" +chip=d0080721060531 +reset_at=110 +keys=$P/key2.txt & pids+=($!)
for p in ${pids[@]}; do wait $p || F=1; done
# the next power-on: the settings are back
one restored KEEP 175 $'Settings restored from flash\n done' "$E" +nv_in=$P/nv.hex +keys=$P/key.txt || F=1
[ $F = 0 ] && echo "RESULT: PASS" || { echo "RESULT: FAIL"; exit 1; }
