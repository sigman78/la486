#!/bin/bash
# The USB host against a model of keyboards and mice (sim/usb_tb.sv), all scenarios at once. About a minute.
set -e
cd "$(dirname "$0")/.."; W=${W:-$PWD/build/open486/hw/rtl/port}; O=${O:-$PWD/build/usb}; mkdir -p $O; rm -f $O/*.out $O/*.log
verilator --binary -j 8 -Wno-fatal -Wno-lint -Wno-style --timing --assert -O3 +define+USB_ONE_PORT --top-module usb_tb -Mdir $O/obj \
  $W/usb_ports.v $W/usbh_*.v sim/usb_device.sv sim/usb_tb.sv > $O/verilator.log 2>&1 || { grep -m20 -A3 '%Error' $O/verilator.log; exit 1; }
i=0
while read -r args; do
  i=$((i + 1)); ( timeout 300 $O/obj/Vusb_tb $args > $O/$i.log 2>&1; r=$(grep -a RESULT $O/$i.log || echo 'RESULT: none')
    echo "${r#RESULT: }  $args: $(grep -a 'reports,' $O/$i.log)"; [ "$r" = 'RESULT: PASS' ] || head -8 $O/$i.log ) > $O/$i.out &
done <<'S'
+kind=0 +mps=8
+kind=0 +mps=64 +ppm=2500
+kind=0 +mps=64 +ppm=-2500 +turn=65
+kind=1 +mps=8 +ppm=2500 +turn=20
+kind=1 +mps=16 +nak=3
+kind=1 +mps=32 +spoil=5
+kind=1 +mps=64 +turn=65
+kind=2 +mps=64 +nak=2 +spoil=7
+kind=2 +mps=8
+kind=3 +mps=64 +ppm=-2500
+kind=4 +mps=64
+kind=5 +mps=64
+kind=5 +mps=16 +nak=2
+kind=0 +low +mps=8 +ppm=15000
+kind=0 +low +mps=8 +ppm=-15000 +turn=65
+kind=3 +low +mps=8 +spoil=6
S
wait; for n in $(seq $i); do cat $O/$n.out; done; [ "$(cat $O/*.out | grep -c "^PASS")" = $i ]
