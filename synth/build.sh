#!/bin/bash
# The bitstream for the ULX3S -> build/ulx3s/ulx3s_pc.bit. usage: [SEEDS="1 2 3"] [SYNTH="-abc9"] build.sh [synth|place|pack|bios]
#   synth   yosys -> net.json        place   nextpnr, all seeds at once -> pnr.N.log, r.N.json, N.config
#   pack    the seed with the fastest PC clock that also reaches the other clocks -> the bitstream
#   bios    only the BIOS is new, the circuit stays: into the placed and routed design that pack takes -> ulx3s_pc_bios.bit. Seconds.
#   FAST=1: with the patched yosys and nextpnr of ecp5-fast-tools and its race of six seeds -> build/ulx3s_fast. Minutes, not an hour.
# GOAL=40: place and route for a CPU clock of 40 MHz, for some margin; it still runs at 37.5. For a release.
# MHZ=50 (with FAST=1): the PC at 50 MHz instead of 37.5 -> build/ulx3s_50. The RAMs' delay for abc9 (ram_delay.py), the CPU's cache RAMs in one row
#   (floor.py), and all seeds to the end, JOBS=5 at a time with 2.5 GB of memory each. Of the first four, 2 and 4 reach 50 and 100 MHz; SEEDS=4 is the best.
# KEEP=1: with the sources as they are. TAG=x: in build/ulx3sx. Without an argument: all of them. Loading it is not done here: docs/development.md.
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; SLANG="-m slang"
case ${MHZ:-37.5} in 37.5) MHZ=;; 50) [ -n "$FAST" ] || { echo "MHZ=50 needs FAST=1"; exit 1; }; TAG=${TAG-_50}; PARAMS="-G PC_HZ=50000000 $PARAMS";;
  *) echo "MHZ is 37.5 or 50"; exit 1;; esac
if [ -n "$FAST" ]; then
  [ $FAST != 1 ] || FAST=$HOME/.local/share/ecp5-fast/1             # the 1 at the end is the version
  TAG=${TAG-_fast}; PATH=$FAST/bin:$PATH; SLANG=                   # its yosys has slang inside
  [ -x $FAST/bin/ecp5-race ] || { echo "$FAST/bin/ecp5-race is missing: https://github.com/sigman78/ecp5-fast-tools"; exit 1; }
fi
O=$ROOT/build/ulx3s$TAG; SRC=$ROOT/build/ulx3s; STEP=${1:-all}; mkdir -p $O; cd $O
R=$SRC/rtl; I="-I$R/cpu/core3 -I$R/cpu/core2 -I$R/fpu3 -I$R/fpu"
if [ $STEP = all ] || [ $STEP = synth ]; then
  [ -n "$KEEP" ] || $ROOT/synth/sources.sh; s=$SECONDS
  OURS="$(ls $ROOT/rtl/top/*.sv $ROOT/rtl/mem/*.sv $ROOT/rtl/pccfpga/*.sv $ROOT/rtl/pccfpga/board/*.sv | xargs)"
  # slang reads our files and wants to know every module in them: the ECP5's cells, and the PC's ports and parameters
  # as an empty module. The real PC takes its place afterwards, read as Verilog.
  cp $(dirname $(readlink -f $(command -v yosys)))/../share/yosys/ecp5/cells_bb.v .
  { echo '(* blackbox *)'; sed -n '/^module pc_soc/,/^);/p' $R/top/pc_soc.v; echo endmodule; } > pc_soc_bb.v
  yosys $SLANG -q -l yosys.log -p "
    read_slang -D SYNTHESIS $(printf -- '-D %s ' $(cat $SRC/defines)) --top ulx3s_pc -G ROM_INIT=\"$SRC/rom.hex\" -G CFG_INIT=\"$SRC/cfg.hex\" $PARAMS $OURS pc_soc_bb.v cells_bb.v
    delete =pc_soc
    read_verilog $(printf -- '-D %s ' $(cat $SRC/defines)) $I $(xargs < $SRC/open486.f)
    hierarchy -check -top ulx3s_pc
    $([ -n "$MHZ" ] && echo "synth_ecp5 -top ulx3s_pc -run begin:map_luts; write_rtlil mid.il" ||
      echo "synth_ecp5 -top ulx3s_pc -json net.json $SYNTH; tee -o stat.txt stat")"
  if [ -n "$MHZ" ]; then                                           # synth_ecp5's step map_luts, with the boxes of ram_delay.py
    L=$(dirname $(readlink -f $(command -v yosys)))/../share/yosys/lattice; python3 -I $ROOT/synth/ram_delay.py $L/cells_sim_ecp5.v $L/brams_map_16kd.v 2300
    yosys -q -l map.log -p "
      read_rtlil mid.il; delete =A:blackbox =A:whitebox; read_verilog -lib -specify -DTIMING=1 -I$L $L/cells_sim_ecp5.v $L/cells_bb_ecp5.v
      hierarchy -check -top ulx3s_pc; check -latchonly -assert; techmap -map +/lattice/latches_map.v
      read_verilog -lib -specify ram_box.v; techmap -max_iter 1 -map ram_in.v; opt_clean
      abc9 -W 300
      delete =LA486_RAMQ; techmap -map ram_out.v; opt_clean; clean
      synth_ecp5 -top ulx3s_pc -run map_cells: -json net.json; tee -o stat.txt stat"; rm mid.il
  fi
  python3 -I $ROOT/synth/check_roms.py net.json $SRC/rom.hex $SRC/cfg.hex
  echo "synth ($((SECONDS - s)) s): $(grep -E 'LUT4|TRELLIS_FF|DP16KD|MULT18X18D|CCU2C|TRELLIS_DPR16X4' stat.txt | tr -s ' ' | tr '\n' ';')"
fi
rm -f goal.lpf; [ -z "$GOAL" ] || { echo "FREQUENCY NET \"app_reset.clk\" $GOAL MHZ;" > goal.lpf; PNR="--lpf goal.lpf $PNR"; }
[ -z "$MHZ" ] || { printf 'FREQUENCY NET "%s" %s MHZ;\n' app_reset.clk 53 mem_reset.clk 104 > goal.lpf    # more than it needs, for the router
  PNR="--lpf goal.lpf --placer-heap-timingweight 100 --pre-place $ROOT/synth/floor.py --parallel-refine --threads 4 --router neg --setting neg/threads=4 $PNR"; }
N="nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --lpf $ROOT/synth/ulx3s.lpf --timing-allow-fail $([ -n "$MHZ" ] || echo --placer-heap-timingweight 30) $PNR"
if [ $STEP = all ] || [ $STEP = place ]; then
 if [ -n "$FAST" ] && [ -z "$MHZ" ]; then ecp5-race "${SEEDS:-1 2 3 4 5 6}" -- $N; else
  for n in ${SEEDS:-1 2 3 4}; do rm -f r.$n.json $n.config; while [ $(jobs -rp | wc -l) -ge ${JOBS:-$([ -n "$MHZ" ] && echo 5 || echo 99)} ]; do wait -n || true; done
    ( s=$SECONDS; timeout ${LIMIT:-4000} $N --seed $n --report r.$n.json --textcfg $n.config -q -l pnr.$n.log || true
      echo "seed $n ($((SECONDS - s)) s): $(grep 'Max frequency' pnr.$n.log | tail -${CLOCKS:-5} | sed 's/.*clock *.\([^:]*\).: *\([0-9.]*\) MHz (\(....\).*/\1 \2 \3/' | tr '\n' ';')" ) &
  done; wait
 fi
fi
if [ $STEP = all ] || [ $STEP = pack ]; then
  R=r.*.json; [ -z "$FAST" ] || [ -n "$MHZ" ] || R=r.$(cat winner).json
  n=$(python3 -I $ROOT/synth/best.py ${MHZ:+app_reset.clk=50 mem_reset.clk=100} $R); ecppack --compress $n.config ulx3s_pc.bit; echo "seed $n -> $O/ulx3s_pc.bit"
fi
if [ $STEP = bios ]; then
  [ -n "$KEEP" ] || $ROOT/synth/sources.sh
  R=r.*.json; [ -z "$FAST" ] || [ -n "$MHZ" ] || R=r.$(cat winner).json
  n=$(python3 -I $ROOT/synth/best.py ${MHZ:+app_reset.clk=50 mem_reset.clk=100} $R); $N --pack-only --write packed.json -q -l pack.log
  python3 -I $ROOT/synth/new_bios.py packed.json $n.config $SRC/rom.hex bios.config; rm packed.json
  ecppack --compress bios.config ulx3s_pc_bios.bit; echo "seed $n with the new BIOS -> $O/ulx3s_pc_bios.bit"
fi
