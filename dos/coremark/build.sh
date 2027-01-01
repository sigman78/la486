#!/bin/bash
# Optional 32-bit FreeDOS benchmark. Arguments replace the optimization flags.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p third_party build/coremark/bench/COREMARK

fetch() {
    local file=$1 url=$2 sum=$3
    if [ ! -f "$file" ]; then
        curl -fsSL --retry 2 "$url" -o "$file.part"
        echo "$sum  $file.part" | sha256sum -c
        mv "$file.part" "$file"
    else
        echo "$sum  $file" | sha256sum -c
    fi
}

cc=i586-pc-msdosdjgpp-gcc
if ! command -v "$cc" >/dev/null; then
    if [ ! -x ".tools/djgpp/bin/$cc" ]; then
        if [ "$(uname -sm)" != 'Linux x86_64' ]; then
            echo "Install $cc on the PATH first" >&2
            exit 1
        fi
        fetch build/coremark/djgpp.tar.bz2 \
            https://github.com/andrewwutw/build-djgpp/releases/download/v3.4/djgpp-linux64-gcc1220.tar.bz2 \
            8464f17017d6ab1b2bb2df4ed82357b5bf692e6e2b7fee37e315638f3d505f00
        mkdir -p .tools
        tar xjf build/coremark/djgpp.tar.bz2 -C .tools
    fi
    export PATH="$PWD/.tools/djgpp/bin:$PATH"
fi

fetch third_party/coremark-1.01.tar.gz \
    https://codeload.github.com/eembc/coremark/tar.gz/refs/tags/v1.01 \
    99c5a6d63af85a281b4e4d6ccb522c446653c435dfec9455ad73ef9e71f28bde
tar xzf third_party/coremark-1.01.tar.gz -C build/coremark
src=build/coremark/coremark-1.01
out=build/coremark/bench/COREMARK
if [ "$#" -eq 0 ]; then
    set -- -O3 -fomit-frame-pointer -funroll-loops
fi
compile() {
    local compiler=$1 exe=$2 port=$3 lib=$4
    shift 4
    "$compiler" "$@" -s -I"$src" -I"$port" -I"$src/linux" "-DFLAGS_STR=\"$* -s $lib\"" \
        '-DMEM_LOCATION="Heap in RAM"' "$src"/core_{list_join,main,matrix,state,util}.c \
        "$port/core_portme.c" "$lib" -o "$exe"
}

# DJGPP's stub loader tool expects a lower-case .exe extension.
compile "$cc" build/coremark/coremark.exe dos/coremark -lemu "$@" -march=i486
mv build/coremark/coremark.exe "$out/COREMARK.EXE"
for name in LICENSE README; do
    sed 's/$/\r/' "$src/$name.md" > "$out/$name.TXT"
done
sed 's/$/\r/' dos/coremark/check.bat > "$out/CHECK.BAT"
printf '@echo off\r\n%s\r\n' 'C:\BENCH\COREMARK\COREMARK.EXE %1 %2 %3 %4 %5 %6 %7 %8 %9' > build/coremark/COREMARK.BAT
echo "Built $out/COREMARK.EXE and build/coremark/COREMARK.BAT"

if [ -n "${RVCC:-}" ]; then
    # CoreMark 1.01 needs a different pointer type on RV64.
    port=$src/linux
    bytes=$("$RVCC" -dM -E - </dev/null | awk '$2 == "__SIZEOF_POINTER__" {print $3}')
    if [ "$bytes" = 8 ]; then port=$src/linux64; fi
    compile "$RVCC" build/coremark/coremark-rv "$port" -lrt "$@"
    echo "Built build/coremark/coremark-rv for RISC-V Linux"
fi
