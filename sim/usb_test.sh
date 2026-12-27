#!/bin/bash
# Simulation of the USB recorder (rtl/test/usb_test.sv) with a model keyboard: it must end up running and report the key. 10 s
set -e
cd "$(dirname "$0")/.."; O=build/usb_test/sim; mkdir -p $O; P=build/open486/hw/rtl/port; [ -d $P ] || scripts/open486.sh
verilator --binary -j 8 -Wno-fatal -Wno-lint -Wno-style --timing -O3 --top-module usb_test_tb -Mdir $O/obj rtl/test/usb_test.sv rtl/pccfpga/reset_sync.sv \
  rtl/pccfpga/board/{pll_core,pll_sys}.sv $P/usbh_{line,xact,enum}.v sim/ecp5_cells.sv sim/usb_device.sv sim/usb_test_tb.sv > $O/verilator.log 2>&1 || { grep -A2 '%Error' $O/verilator.log; exit 1; }
(cd $O; ./obj/Vusb_test_tb > sim.log); tools/usb_test.py --file $O/usb_test.txt > $O/read.txt
if grep -q 'complaints of the device: 0' $O/sim.log && grep -q 'RUNNING, full speed, device type 1' $O/read.txt && grep -q '02 00 04 00 00 00 00 00' $O/read.txt
then echo "usb_test: PASS"; else cat $O/sim.log; tail -5 $O/read.txt; echo "usb_test: FAIL"; exit 1; fi
