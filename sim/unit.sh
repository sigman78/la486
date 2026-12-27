#!/bin/bash
# The tests of our own modules. usage: unit.sh
set -e
cd "$(dirname "$0")/.."; O=build/unit; mkdir -p $O
RTL="rtl/pccfpga/*.sv rtl/mem/*.sv"
VL="verilator --binary --timing -j 8 -O3 -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDPARAM"
# the PC at 40 MHz; at a speed unrelated to the SDRAM's; and at one where its own side is the faster
for p in 25.0 17.3 8.1; do
  $VL -GPC_PERIOD=$p --top-module line_port_tb -Mdir $O/line_$p sim/line_port_tb.sv sim/la486_memory.sv sim/sdram_model.sv $RTL > $O/line_$p.log 2>&1 &
done; wait
F=0
for p in 25.0 17.3 8.1; do for s in 1 2 3; do $O/line_$p/Vline_port_tb +seed=$s > $O/line_$p.$s.txt 2>&1 & done; done; wait
for p in 25.0 17.3 8.1; do for s in 1 2 3; do
  echo "line_port, PC clock $p ns, seed $s: $(grep -h 'takes' $O/line_$p.$s.txt)"; grep -E 'PASS|FAIL|rror' $O/line_$p.$s.txt | head -5
  grep -q '^PASS' $O/line_$p.$s.txt || F=1
done; done; exit $F
