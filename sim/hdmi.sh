#!/bin/bash
# Picture and sound over HDMI (rtl/top/hdmi_out.sv) against the monitor model, both pixel clocks, and DVI. 30 seconds
set -e
cd "$(dirname "$0")/.."; O=$PWD/build/sim/hdmi; mkdir -p $O
verilator --binary -j 8 -Wno-fatal -Wno-lint -Wno-style --timing -O3 --top-module hdmi_tb -Mdir $O/obj rtl/top/hdmi_out.sv rtl/pccfpga/tmds_{encoder,serializer}.sv \
  sim/dvi_monitor.sv sim/hdmi_tb.sv > $O/verilator.log 2>&1 || { grep -m10 -A3 '%Error' $O/verilator.log; exit 1; }
run() { mkdir -p $O/$1; cd $O/$1; shift; ../obj/Vhdmi_tb "$@" > sim.log 2>&1; }
(run 25) & (run 28 +is28) & (run dvi +dvi) & wait
python3 -I sim/hdmi_check.py $O
