#!/bin/bash
# Make a copy of open486's hw/rtl ready for yosys and the ECP5. usage: ecp5.sh DIR/hw/rtl
set -e
R=$1; [ -f "$R/top/pc_soc.v" ] || { echo "ecp5.sh: no top/pc_soc.v in '$R'"; exit 1; }
sed -i 's/(\* *rom_style = "[^"]*" *\*)//' $(find $R -name '*.v')          # yosys would obey: no ROM in ECP5 LUT RAM
sed -i 's/`ifdef SYNTHESIS/`ifdef XILINX_PRIMITIVES/' $R/cpu/core3/c3_agu.v $R/fpu3/fpu3n_div.v    # CARRY4, LUT6
# Two RAMs without an order for colliding reads (patches/0004; here for upstream's own sources)
grep -q 'no_rw_check' $R/port/vga_core.v || sed -i '/reg \[17:0\] dac_ram /s/ram_style = "block"/ram_style = "block", no_rw_check/' $R/port/vga_core.v
grep -q 'no_rw_check' $R/port/ide_sd.v || sed -i 's/^reg  \[31:0\] ram \[0:4095\];/(* no_rw_check *) &/' $R/port/ide_sd.v
grep -q 'no_rw_check' $R/port/vga_core.v; grep -q 'no_rw_check' $R/port/ide_sd.v
