#!/bin/bash
# GFXBENCH for DOS: the program and the batch file that starts it. Extra arguments go to the compiler.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=build/gfxbench
mkdir -p $out/bench/GFXBENCH
dos/gamedev/cross.sh dos/gfxbench/gfxbench.c -O3 -fomit-frame-pointer "$@" -lm
mv build/gamedev/gfxbench.exe $out/bench/GFXBENCH/GFXBENCH.EXE
printf '@echo off\r\nC:\r\ncd \\BENCH\\GFXBENCH\r\nGFXBENCH.EXE %%1 %%2 %%3 %%4\r\ncd \\\r\n' > $out/GFXBENCH.BAT
echo "Built $out/bench/GFXBENCH/GFXBENCH.EXE and $out/GFXBENCH.BAT"
