#!/bin/bash
# Synthesize a CPU or the whole open486 SoC for the ECP5 -> tmp/fit/NAME/{net.json,stat.txt}
# usage: synth.sh core3_nofpu|core3_fpu|z486_nofpu|z486_fpu|soc_trim|soc_min|soc_fpu|core3_la486|soc_la486     RAMS=1: stop once memories are mapped;  HIER=1: no flattening, sizes per module, no netlist;  TAG=x: into tmp/fit/NAMEx
# *_la486: from build/open486 (our patches) with the real no-x87 CPU; soc_la486 is soc_min as sim/build.sh builds it: 30 MB, 40 MHz,
# one clock for the PC. The others are upstream's sources, with an empty x87.
set -e
cd "$(dirname "$0")/../.."
N=$1; ROOT=$PWD; O=$ROOT/tmp/fit/$N${HIER:+_hier}$TAG; H=$ROOT/experiments/ecp5_fit; S=$O/src; rm -rf $O/src; mkdir -p $S
finish() {
  if [ "$RAMS" ]; then echo "synth_ecp5 -top ooc_wrap -run begin:map_ffs; tee -o $O/stat.txt stat"
  elif [ "$HIER" ]; then echo "synth_ecp5 -noflatten -top ooc_wrap; tee -o $O/stat.txt stat -hierarchy"
  else echo "synth_ecp5 -top ooc_wrap -json $O/net.json; tee -o $O/stat.txt stat"; fi; }
if [[ $N == z486_* ]]; then
  X=0; [ $N = z486_fpu ] && X=1
  git -C third_party/z486 archive HEAD | tar x -C $S; cd $S       # the ROM images are read by bare name from here
  sed -i 's/\$value\$plusargs("rom_dir=%s", rom_dir)/1'"'"'b0/' z486_roms.sv        # slang has no $value$plusargs
  sed -i 's/(\* r[ao]mstyle = "[^"]*" \*)//' *.sv *.svh x87/*.sv x87/*.svh          # Altera's M10K / MLAB
  F=$(grep -v '^boards/' boards/common/rtl_sources.f | tr '\n' ' ')
  A="--allow-use-before-declare --unroll-limit=100000 --translate-off-format synthesis,translate_off,translate_on -D SYNTHESIS -I. -Ix87"
  yosys -m slang -q -l $O/ports.log -p "read_slang $A --top z486 -G ENABLE_X87=$X $F; write_json $O/ports.json"
  python3 -I $H/mkwrap.py $O/ports.json z486 $O/wrap.v clk ENABLE_X87=$X
  yosys -m slang -q -l $O/yosys.log -p "read_slang $A --top ooc_wrap $F $O/wrap.v; $(finish)"
else
  U=third_party/open486_fpga; [[ $N == *_la486 ]] && { scripts/open486.sh; U=build/open486; }
  git -C $U archive HEAD hw/rtl | tar x -C $S; cd $S; R=hw/rtl
  sed -i 's/(\* *rom_style = "[^"]*" *\*)//' $R/*/*.v $R/*/*/*.v                    # yosys would obey: no ROM in ECP5 LUT RAM
  sed -i 's/`ifdef SYNTHESIS/`ifdef XILINX_PRIMITIVES/' $R/cpu/core3/c3_agu.v $R/fpu3/fpu3n_div.v    # CARRY4, LUT6
  # the palette RAM reads one address while it writes another: ECP5 block RAM has no defined order for a collision
  sed -i '/reg \[17:0\] dac_ram /s/ram_style = "block"/ram_style = "block", no_rw_check/' $R/port/vga_core.v
  # the disk's sector buffer: the same for its two ports (assumed: the CPU and the card never use one word at once)
  sed -i 's/^reg  \[31:0\] ram \[0:4095\];/(* no_rw_check *) &/' $R/port/ide_sd.v
  F=$(sed 's/#.*//' $R/pc_soc.f | grep -v cpu_core2)
  # the stub is a size estimate, not a working no-FPU CPU
  [[ $N == *_fpu || $N == soc_fpu ]] || F="$(echo "$F" | grep -v c3_fpu.v) $H/c3_fpu_stub.v"
  [[ $N == *_la486 ]] && F="$(echo "$F" | grep -v c3_fpu_stub) $ROOT/rtl/cpu/c3_nofpu.v"
  F=$(echo $F); I="-I$R/cpu/core3 -I$R/cpu/core2 -I$R/fpu3 -I$R/fpu"; D="-D CORE3 -D FPU3N -D SYS75 -D C3_FPX_DIRECT"
  case $N in
  core3_*) [ $N = core3_la486 ] && D="-D CORE3 -D SYS1CLK -D NO_FPU"
           T=cpu_core3; C=clk,clk_fpu:clk; P= ;;
  soc_*)   T=pc_soc; C=clk,clk_cpu:clk,clk_fpu:clk,ui_clk,clk_vga,clk_svga,usb_clk,eth_tx_clk,eth_rx_clk; P="BOOT_FLASH=1 CLK_HZ=50000000"
           D="$D -D L2_CACHE -D SCAN_BRAM -D BLT_BRAM -D DBGMON_LITE -D NO_NE2000"
           if [ $N != soc_fpu ]; then
             sed -i 's/L2_IB = 13;/L2_IB = 12;/' $R/top/pc_soc.v                             # L2: 64 KB, not 128
           fi
           if [ $N = soc_la486 ]; then
             D="-D CORE3 -D SYS1CLK -D DDR1CLK -D NO_FPU -D L2_CACHE -D SCAN_BRAM -D BLT_BRAM -D DBGMON_LITE -D NO_NE2000"
             C=${C/ui_clk/ui_clk:clk}; P="BOOT_FLASH=1 CLK_HZ=40000000 RAM_MB=30 VRAM_KB=1792 L2_IDX_BITS=12"
           fi
           if [ $N = soc_min ] || [ $N = soc_la486 ]; then       # and no 2D accelerator, SVGA modes, CD menu, second USB port (emptied, not removed)
             $ROOT/scripts/lean.sh $R
           fi ;;
  esac
  yosys -q -l $O/ports.log -p "read_verilog $D $I $F; hierarchy -top $T; proc; write_json $O/ports.json"
  python3 -I $H/mkwrap.py $O/ports.json $T $O/wrap.v $C $P
  yosys -q -l $O/yosys.log -p "read_verilog $D $I $F $O/wrap.v; $(finish)"
fi
