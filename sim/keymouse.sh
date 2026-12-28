#!/bin/bash
# dos/keymouse.S with the real BIOS, keyboard controller and clock chip: sim/tests/keymouse.S, its six parts at once. About a minute.
cd "$(dirname "$0")/.."; dos/build.sh > /dev/null || exit 1
for p in 1 2 3 4 5 6; do PART=$p NAME=keymouse$p sim/run.sh keymouse +max_cycles=${MAX:-25000000} & J="$J $!"; done
bad=0; for j in $J; do wait $j || bad=1; done
for p in 1 2 3 4 5 6; do grep -a 'FAIL at' build/sim/run_keymouse$p/console.txt; done; [ $bad = 0 ] && echo "keymouse: PASS"; exit $bad
