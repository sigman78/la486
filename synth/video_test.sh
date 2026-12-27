#!/bin/bash
# The bitstream of rtl/test/video_test.sv -> build/video_test/video_test.bit (a minute)
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; O=$ROOT/build/video_test; mkdir -p $O; cd $O; (cd $ROOT; scripts/open486.sh)
cp $(dirname $(readlink -f $(command -v yosys)))/../share/yosys/ecp5/cells_bb.v .
F=$(echo $ROOT/rtl/test/video_test.sv $ROOT/rtl/top/{video_clocks,hdmi_out,audio_jack}.sv $ROOT/rtl/pccfpga/{tmds_encoder,tmds_serializer,reset_sync}.sv $ROOT/rtl/pccfpga/board/{gpdi_out,pll_sys}.sv $ROOT/build/open486/hw/rtl/port/uart_{rx,tx}.v)
yosys -m slang -q -l yosys.log -p "read_slang -D SYNTHESIS --top video_test $F cells_bb.v; synth_ecp5 -top video_test -json net.json"
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --lpf $ROOT/synth/video_test.lpf --report r.json --textcfg video_test.config -q -l pnr.log
grep 'Max frequency' pnr.log | tail -5; ecppack --compress video_test.config video_test.bit; echo "$O/video_test.bit"
