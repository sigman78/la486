#!/bin/bash
# The Bluetooth receiver's line against a model of the ESP32-C6 (sim/ble_tb.sv), with its clock right and 2 % off, all at once. About a minute; RUNS="4:0" for some of them.
set -e
cd "$(dirname "$0")/.."; W=${W:-$PWD/build/open486/hw/rtl/port}; O=$PWD/build/ble_line; mkdir -p $O
verilator --binary -j 8 -Wno-fatal -Wno-lint -Wno-style --timing --assert -O3 +define+USB_ONE_PORT +define+BLE_PORT --top-module ble_tb -Mdir $O/obj \
  $W/usb_ports.v $W/ble_port.v $W/ble_text.v $W/usb_keyboard.v $W/usb_mouse.v $W/gameport.v $W/usbh_*.v sim/usb_device.sv sim/ble_tb.sv > $O/verilator.log 2>&1 || { grep -m20 -A3 '%Error' $O/verilator.log; exit 1; }
RUNS="${RUNS:-1:0 1:20000 1:-20000 2:0 2:20000 2:-20000 3:0 4:0 4:20000 4:-20000 5:0 5:20000 5:-20000}"
for r in $RUNS; do timeout 300 $O/obj/Vble_tb +part=${r%:*} +ppm=${r#*:} > $O/$r.log 2>&1 & done; wait
F=0; for r in $RUNS; do echo "part ${r%:*}, the C6's clock off by ${r#*:} ppm: $(grep -a RESULT $O/$r.log || echo none)"; grep -a FAIL $O/$r.log | head -12 || true; grep -qa 'RESULT: PASS' $O/$r.log || F=1; done; exit $F
