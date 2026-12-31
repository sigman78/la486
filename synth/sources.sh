#!/bin/bash
# What the board's bitstream and its simulation are both made of -> build/ulx3s/{rtl,rom.hex,cfg.hex,open486.f,defines}
# open486 with patches/, lean (scripts/lean.sh), ready for yosys (scripts/ecp5.sh); the BIOS; the boot settings.
set -e
cd "$(dirname "$0")/.."; scripts/open486.sh; ROOT=$PWD; W=$ROOT/build/open486; O=$ROOT/build/ulx3s; mkdir -p $O
make -s -C $W/bios/sys MEM_MB=30 > $O/bios.log; make -s -B -C $W/bios/vga SVGA_640=1 >> $O/bios.log
cat $W/build/rom/sys/sysbios.bin $W/build/rom/vga/vgabios.bin > $O/rom.bin
python3 $W/tools/bin2hex32.py $O/rom.bin $O/rom.hex --total 0x18000 > /dev/null
python3 $W/tools/mkbootcfg.py $O/cfg.hex --quick-boot --defaults --mem-mb 30 --no-fpu --hd 4161,16,63 > /dev/null   # the BIOS takes the size from the card
rm -rf $O/rtl; cp -r $W/hw/rtl $O/rtl; R=$O/rtl; scripts/lean.sh $R; scripts/ecp5.sh $R
# without core 2 and the x87 units (fpu_decode stays: it knows the instructions' forms)
{ sed 's/#.*//' $R/pc_soc.f | grep -v 'cpu_core2\|c3_fpu\.v\|fpu3/\|fpu/fpu\.v\|fpu_arith\|fpu_fpipe' | sed "s|[^ ]*hw/rtl|$R|" | xargs -n1
  echo $ROOT/rtl/cpu/c3_nofpu.v; } > $O/open486.f
echo CORE3 SYS1CLK DDR1CLK NO_FPU L2_CACHE SCAN_BRAM BLT_BRAM NO_NE2000 DBGMON_LITE LA486 UART_KBD HOST_PORT USB_ONE_PORT VGA_NO_BORDER VGA_60HZ NV_FLASH SVGA_640 BLE_PORT IO_RD_REG C3_SMALL > $O/defines
