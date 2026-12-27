#!/bin/bash
# Make a copy of open486's hw/rtl lean: the 2D accelerator, SVGA scanout, CD menu and second USB port become empty modules
# (their outputs 0). For synthesis and simulation alike. usage: lean.sh DIR/hw/rtl
set -e
H=$(cd "$(dirname "$0")/../experiments/ecp5_fit" && pwd); P=$1/port
[ -f "$P/blt2d.v" ] || { echo "lean.sh: no blt2d.v in '$P'"; exit 1; }
python3 -I $H/stubout.py $P/blt2d.v blt2d; python3 -I $H/stubout.py $P/svga_scanout.v svga_scanout
python3 -I $H/stubout.py $P/cd_menu.v cd_menu; python3 -I $H/stubout.py $P/usbh_host.v usbh_host usbh_none
sed -i 's/^usbh_host h2 /usbh_none h2 /' $P/usb_ports.v; grep -q '^usbh_none h2 ' $P/usb_ports.v
# pc_soc's debug print looks inside the accelerator
perl -0pi -e 's{// synthesis translate_off\nalways @\(posedge bk_clk\) if \(\$test\$plusargs\("blttrace"\).*?// synthesis translate_on\n}{}s' $P/../top/pc_soc.v
! grep -q blttrace $P/../top/pc_soc.v
