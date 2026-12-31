#!/bin/bash
# The whole PC as it will be built for the ULX3S, in Verilator -> build/sim/obj/Vtb_sysbios. usage: [FULL=1] build.sh
# open486 with patches/, no x87, 30 MB of RAM and a 64 KB L2 at 40 MHz, on the SDRAM model at 100 MHz.
# The lean PC (scripts/lean.sh), the one that fits the chip. FULL=1 keeps those blocks, -> build/sim_full.
set -e
cd "$(dirname "$0")/.."; scripts/open486.sh; ROOT=$PWD; W=$ROOT/build/open486; O=$ROOT/build/sim${FULL:+_full}; mkdir -p $O
make -s -C $W/bios/sys MEM_MB=30 > $O/bios.log; make -s -B -C $W/bios/vga SVGA_640=$([ -n "$FULL" ] && echo 0 || echo 1) >> $O/bios.log
cat $W/build/rom/sys/sysbios.bin $W/build/rom/vga/vgabios.bin > $O/rom.bin
python3 $W/tools/bin2hex32.py $O/rom.bin $O/rom.hex --total 0x18000
R=$W/hw/rtl
[ -n "$FULL" ] || { rm -rf $O/rtl; cp -r $R $O/rtl; R=$O/rtl; scripts/lean.sh $R; }
# without core 2 and the x87 units (fpu_decode stays: it knows the instructions' forms)
SRC=$(sed 's/#.*//' $R/pc_soc.f | grep -v 'cpu_core2\|c3_fpu\.v\|fpu3/\|fpu/fpu\.v\|fpu_arith\|fpu_fpipe' | sed "s|[^ ]*hw/rtl|$R|")
DEF="CORE3 SYS1CLK DDR1CLK NO_FPU L2_CACHE SCAN_BRAM BLT_BRAM UART_KBD NO_NE2000 LA486 RAM_COLLIDE IO_RD_REG C3_SMALL $DEFINES"
[ -n "$FULL" ] || DEF="$DEF USB_ONE_PORT SVGA_640"
verilator --binary -j 16 -Wno-fatal -Wno-lint -Wno-style -Wno-USEBEFOREDECL --timing --threads ${THREADS:-4} -O3 -CFLAGS -O2 --assert \
  -I$R/cpu/core2 -I$R/cpu/core3 -I$R/fpu -I$R/fpu3 $(printf -- '+define+%s ' $DEF) --top-module tb_sysbios \
  -GCAPTURE=1 -GMAX_CYCLES=900000000 -GROM_HEX='"build/rom.hex"' -GCFG_HEX='"build/cfg.hex"' -GFRAME_FILE='"build/frame.ppm"' \
  -Mdir $O/obj $W/sim/sysbios/tb_sysbios.v $W/sim/common/sd_card_model.v $W/sim/common/spi_flash_model.v \
  $ROOT/sim/la486_memory.sv $ROOT/sim/sdram_model.sv $ROOT/rtl/pccfpga/*.sv $ROOT/rtl/mem/*.sv $ROOT/rtl/cpu/c3_nofpu.v $SRC \
  > $O/verilator.log 2>&1 || { grep -m20 '%Error' $O/verilator.log; exit 1; }
echo "built $O/obj/Vtb_sysbios"
