#!/bin/bash
# The bitstream for the ULX3S -> build/ulx3s/ulx3s_pc.bit. usage: [SEEDS="1 2 3"] [SYNTH="-abc9"] build.sh [synth|place|pack]
#   synth   yosys -> net.json        place   nextpnr, all seeds at once -> pnr.N.log, r.N.json, N.config
#   pack    the seed with the fastest PC clock that also reaches the other clocks -> the bitstream
# KEEP=1: with the sources as they are. TAG=x: in build/ulx3sx. Without an argument: all of them. Loading it is not done here: README.md, "On the board".
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; O=$ROOT/build/ulx3s$TAG; SRC=$ROOT/build/ulx3s; STEP=${1:-all}; mkdir -p $O; cd $O
R=$SRC/rtl; I="-I$R/cpu/core3 -I$R/cpu/core2 -I$R/fpu3 -I$R/fpu"
if [ $STEP = all ] || [ $STEP = synth ]; then
  [ -n "$KEEP" ] || $ROOT/synth/sources.sh; s=$SECONDS
  OURS="$(ls $ROOT/rtl/top/*.sv $ROOT/rtl/mem/*.sv $ROOT/rtl/pccfpga/*.sv $ROOT/rtl/pccfpga/board/*.sv | xargs)"
  # slang reads our files and wants to know every module in them: the ECP5's cells, and the PC's ports and parameters
  # as an empty module. The real PC takes its place afterwards, read as Verilog.
  cp $(dirname $(readlink -f $(command -v yosys)))/../share/yosys/ecp5/cells_bb.v .
  { echo '(* blackbox *)'; sed -n '/^module pc_soc/,/^);/p' $R/top/pc_soc.v; echo endmodule; } > pc_soc_bb.v
  yosys -m slang -q -l yosys.log -p "
    read_slang -D SYNTHESIS $(printf -- '-D %s ' $(cat $SRC/defines)) --top ulx3s_pc -G ROM_INIT=\"$SRC/rom.hex\" -G CFG_INIT=\"$SRC/cfg.hex\" $PARAMS $OURS pc_soc_bb.v cells_bb.v
    delete =pc_soc
    read_verilog $(printf -- '-D %s ' $(cat $SRC/defines)) $I $(xargs < $SRC/open486.f)
    hierarchy -check -top ulx3s_pc
    synth_ecp5 -top ulx3s_pc -json net.json $SYNTH; tee -o stat.txt stat"
  python3 -I $ROOT/synth/check_roms.py net.json $SRC/rom.hex $SRC/cfg.hex
  echo "synth ($((SECONDS - s)) s): $(grep -E 'LUT4|TRELLIS_FF|DP16KD|MULT18X18D|CCU2C|TRELLIS_DPR16X4' stat.txt | tr -s ' ' | tr '\n' ';')"
fi
if [ $STEP = all ] || [ $STEP = place ]; then
  for n in ${SEEDS:-1 2 3 4}; do rm -f r.$n.json $n.config
    ( s=$SECONDS; timeout ${LIMIT:-4000} nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json net.json --lpf $ROOT/synth/ulx3s.lpf --seed $n --timing-allow-fail \
        --placer-heap-timingweight 30 $PNR --report r.$n.json --textcfg $n.config -q -l pnr.$n.log || true
      echo "seed $n ($((SECONDS - s)) s): $(grep 'Max frequency' pnr.$n.log | tail -${CLOCKS:-5} | sed 's/.*clock *.\([^:]*\).: *\([0-9.]*\) MHz (\(....\).*/\1 \2 \3/' | tr '\n' ';')" ) &
  done; wait
fi
if [ $STEP = all ] || [ $STEP = pack ]; then
  n=$(python3 -I $ROOT/synth/best.py r.*.json); ecppack --compress $n.config ulx3s_pc.bit; echo "seed $n -> $O/ulx3s_pc.bit"
fi
