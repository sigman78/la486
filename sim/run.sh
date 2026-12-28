#!/bin/bash
# Run the PC built by build.sh (FULL=1: the full one). Each run has its own folder build/sim/run_NAME: console.txt, sim.log, *.png.
#   run.sh disktest|...          one of open486's boot-sector tests (bios/sys/test)
#   run.sh nofpu|memmap          one of ours (sim/tests)
#   run.sh IMAGE.img C,H,S [plusargs]   boot a disk image, e.g. FreeDOS: +capture_at=N, +capture_every=N, +keys=FILE
# NAME=x names the folder. Fails if a test does not end with PASS, or if the SDRAM model saw a broken rule.
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; W=$ROOT/build/open486; O=$ROOT/build/sim${FULL:+_full}; T=$1; shift
N=${NAME:-$(basename "$T" .img)}; R=$O/run_$N; rm -rf "$R"; mkdir -p "$R/build"
if [ -f "$T" ]; then WANT='SDRAM model: 0 errors'
  cp "$T" "$R/disk.img"; HD=$1; shift
else WANT='RESULT: PASS'
  S=$ROOT/sim/tests/$T.S; [ -f "$S" ] || S=$W/bios/sys/test/$T.S
  as --32 ${PART:+--defsym PART=$PART} -I "$ROOT/sim/tests" -o "$R/t.o" "$S"; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o "$R/t.bin" "$R/t.o"
  python3 $W/bios/sys/test/mkdisk.py "$R/t.bin" "$R/disk.img"; HD=4,16,63
fi
cp $O/rom.hex "$R/build/"
python3 $W/tools/mkbootcfg.py "$R/build/cfg.hex" --hd $HD --quick-boot --mem-mb 30 --no-fpu
cd "$R"; s=$SECONDS
# the space bar ends the BIOS's wait at its start screen
printf '%s\n' '0 00' '20000 29' '20000 f0' '0 29' > keys.txt
[[ " $* " == *" +keys="* ]] || set -- +keys=keys.txt "$@"
SD=+sd_bin=disk.img; [ $(stat -c %s disk.img) -le 33554432 ] || SD=+sd_file=disk.img      # the card model's own memory ends at 32 MB
$O/obj/Vtb_sysbios $SD "$@" > sim.log 2>&1 & P=$!
trap 'kill $P 2>/dev/null; exit 1' TERM INT; wait $P || true
cp build/console.txt .; for f in build/*.ppm; do [ -f "$f" ] && python3 $W/tools/ppm2png.py "$f" "$(basename "$f" .ppm).png" > /dev/null; done
echo "$N ($((SECONDS - s)) s): $(grep -aE 'RESULT|ERROR|TIMEOUT|rule for' sim.log | sort | uniq -c | head -5 | tr -s ' ' | tr '\n' ';') $(grep -a 'SDRAM model' sim.log)"
# a disk image runs until its +max_cycles or +capture_at: the testbench calls the first a TIMEOUT and FAIL, here it is the plan
[ "$HD" != 4,16,63 ] && { grep -qa "$WANT" sim.log; exit; }
grep -qa "$WANT" sim.log && ! grep -qa 'RESULT: FAIL' sim.log
