#!/bin/bash
# The whole board in Verilator (sim/ulx3s_tb.sv). usage: [KEEP=1] [PC_HZ=50000000] ulx3s.sh build -> build/ulx3s/sim/obj
#                                                        ulx3s.sh NAME [plusargs]   -> build/ulx3s/sim/run_NAME: console.txt, sim.log, *.png
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; W=$ROOT/build/open486; O=$ROOT/build/ulx3s/sim; mkdir -p $O; R=$ROOT/build/ulx3s/rtl
if [ "$1" = build ]; then
  [ -n "$KEEP" ] || synth/sources.sh
  verilator --binary -j 16 -Wno-fatal -Wno-lint -Wno-style -Wno-USEBEFOREDECL --timing --threads ${THREADS:-1} -O3 -CFLAGS -O2 --assert \
    -I$R/cpu/core2 -I$R/cpu/core3 -I$R/fpu -I$R/fpu3 $(printf -- '+define+%s ' $(cat build/ulx3s/defines) RAM_COLLIDE) --top-module ulx3s_tb ${PC_HZ:+-GPC_HZ=$PC_HZ} -Mdir $O/obj \
    $(cat build/ulx3s/open486.f) rtl/pccfpga/*.sv rtl/pccfpga/board/*.sv rtl/mem/*.sv rtl/top/*.sv \
    $W/sim/common/sd_card_model.v $W/sim/common/spi_flash_model.v sim/clock_chip.sv sim/usb_device.sv sim/ecp5_cells.sv sim/dvi_monitor.sv sim/sdram_model.sv sim/ulx3s_tb.sv > $O/verilator.log 2>&1 || { grep -m20 -A3 '%Error' $O/verilator.log; exit 1; }
  echo "built $O/obj/Vulx3s_tb"; exit
fi
N=$1; shift; D=$O/run_$N; rm -rf $D; mkdir -p $D; cp build/ulx3s/{rom,cfg}.hex $D/; for a in "$@"; do case $a in +keys=*) cp "${a#+keys=}" $D/keys.txt;; +usb_keys=*) cp "${a#+usb_keys=}" $D/usb_keys.txt;; +ble_keys=*) cp "${a#+ble_keys=}" $D/ble_keys.txt;; +sd_bin=*) cp "${a#+sd_bin=}" $D/disk.img;; esac; done
cd $D; s=$SECONDS; A=(); for a in "$@"; do case $a in +keys=*) A+=(+keys=keys.txt);; +usb_keys=*) A+=(+usb_keys=usb_keys.txt);; +ble_keys=*) A+=(+ble_keys=ble_keys.txt);; +sd_bin=*) A+=(+sd_bin=disk.img);; *) A+=("$a");; esac; done
$O/obj/Vulx3s_tb "${A[@]}" > sim.log 2>&1 || true
for f in *.ppm; do [ -f "$f" ] && python3 -Ic "import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])" "$f" "${f%.ppm}.png" && rm "$f"; done
echo "$N ($((SECONDS - s)) s)"; grep -a '^\[tb\]\|^\[dvi\]' sim.log; grep -qa 'RESULT: PASS' sim.log
