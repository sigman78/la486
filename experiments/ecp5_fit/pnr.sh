#!/bin/bash
# Place and route one synthesized CPU with one seed. usage: pnr.sh NAME SEED [MHz]
cd "$(dirname "$0")/../../tmp/fit/$1" || exit 1
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --freq ${3:-60} --seed $2 --timing-allow-fail \
   --lpf-allow-unconstrained --report r$2.json -q -l pnr$2.log
echo "$1 seed $2: $(grep 'Max frequency' pnr$2.log | tail -1 | sed 's/.*: //')"
