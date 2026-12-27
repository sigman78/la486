#!/bin/bash
# Place and route one synthesized design with one seed. usage: [TAG=name OPT="nextpnr options"] pnr.sh NAME SEED [MHz]
# -> tmp/fit/NAME/r[TAG.]SEED.json, pnr[TAG.]SEED.log
cd "$(dirname "$0")/../../tmp/fit/$1" || exit 1; T=${TAG:+$TAG.}$2
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --freq ${3:-60} --seed $2 --timing-allow-fail $OPT \
   --lpf-allow-unconstrained --report r$T.json -q -l pnr$T.log
echo "$1 ${TAG:+$TAG }seed $2: $(grep 'Max frequency' pnr$T.log | grep -v 'vga\|usb\|ui_clk' | tail -1 | sed 's/.*: //')"
