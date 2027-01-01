#!/bin/bash
# Build one DOS program. The first source chooses the driver and output name.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$root/build/gamedev
sdk=$out/allegro
run=no
if [ "${1:-}" = --run ]; then run=yes; shift; fi
if [ "$#" = 0 ]; then set -- "$root/dos/gamedev/orbit.c"; fi
src=$1
shift
name=$(basename "$src")
base=${name%.*}
if [[ $run = yes && ! $base =~ ^[A-Za-z0-9_]{1,8}$ ]]; then
    echo "Use a DOS name of up to eight letters, digits or underscores" >&2
    exit 2
fi
flags=()
case "$name" in
    *.c|*.C) cc=gcc; flags=(-x c -fgnu89-inline) ;;
    *.cpp|*.CPP|*.cc|*.cxx) cc=g++;;
    *) echo "usage: $0 [--run] SOURCE.c|SOURCE.cpp [compiler options]" >&2; exit 2 ;;
esac
cc=i586-pc-msdosdjgpp-$cc
if ! command -v "$cc" >/dev/null; then
    export PATH="$root/.tools/djgpp/bin:$PATH"
    if ! command -v "$cc" >/dev/null; then
        if [ "$(uname -sm)" != "Linux x86_64" ]; then
            echo "Install $cc on the PATH first" >&2
            exit 1
        fi
        mkdir -p "$root/.tools" "$out"
        archive=$out/djgpp.tar.bz2
        curl -fsSL --retry 2 -o "$archive" \
            https://github.com/andrewwutw/build-djgpp/releases/download/v3.4/djgpp-linux64-gcc1220.tar.bz2
        echo "8464f17017d6ab1b2bb2df4ed82357b5bf692e6e2b7fee37e315638f3d505f00  $archive" | sha256sum -c
        tar xjf "$archive" -C "$root/.tools"
    fi
fi
"$root/dos/gamedev/setup.py"
exe="$out/$base.exe"
"$cc" -march=i486 -O2 -Wall -s -I"$sdk/include" -L"$sdk/lib" "${flags[@]}" "$src" -x none "$@" -o "$exe" -lalleg -lemu
echo "Built $exe"

if [ "$run" = yes ]; then
    "$root/tools/send.py" --force --quit "$exe" 'C:\CODE\HOST'
    "$root/tools/console.py" --type "C:\\CODE\\HOST\\${base^^}.EXE<Enter>" --for 1 >/dev/null
fi
