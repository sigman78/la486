#!/bin/bash
# The bitstream of rtl/test/usb_test.sv -> build/usb_test/usb_test.bit (half a minute)
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; O=$ROOT/build/usb_test; mkdir -p $O; cd $O; (cd $ROOT; scripts/open486.sh)
cp $(dirname $(readlink -f $(command -v yosys)))/../share/yosys/ecp5/cells_bb.v .
{ grep -v '^#' $ROOT/synth/ulx3s.lpf | grep 'clk_25mhz\|"ftdi_\|"led\[\|"usb_fpga\|"wifi_gpio0'; sed -n 's/PULLMODE=NONE/PULLMODE=DOWN/; /IOBUF.*usb_fpga_bd/p' $ROOT/synth/ulx3s.lpf; echo 'BLOCK ASYNCPATHS; BLOCK RESETPATHS;'; } > usb_test.lpf
P=$ROOT/build/open486/hw/rtl/port
F=$(echo $ROOT/rtl/test/usb_test.sv $ROOT/rtl/pccfpga/reset_sync.sv $ROOT/rtl/pccfpga/board/{pll_core,pll_sys}.sv $P/usbh_{line,xact,enum}.v)
yosys -m slang -q -l yosys.log -p "read_slang -D SYNTHESIS --top usb_test $F cells_bb.v; synth_ecp5 -top usb_test -json net.json"
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --lpf usb_test.lpf --report r.json --textcfg usb_test.config -q -l pnr.log
grep 'Max frequency' pnr.log | tail -2; ecppack --compress usb_test.config usb_test.bit; echo "$O/usb_test.bit"
