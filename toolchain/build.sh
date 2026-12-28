#!/bin/bash
# The patched yosys and nextpnr that FAST=1 synth/build.sh uses, from their sources -> .tools/fast. What the patches do: README.md here.
#   usage: toolchain/build.sh [yosys|train|nextpnr|pack]       without an argument: the first three
#   yosys    yosys and abc                       train   once more, with a recording of la486's own synthesis (gcc's PGO): 10 to 20 % faster
#   nextpnr  nextpnr-ecp5 for the 85F            pack    .tools/fast with all licenses -> build/fast-tools/la486-fast-tools-linux-x64.tar.xz
# Ubuntu 24.04: apt install git cmake ninja-build g++ bison flex libfl-dev zlib1g-dev libjemalloc2 python3-dev libeigen3-dev \
#   libboost-{filesystem,iostreams,program-options,system,thread}-dev
# JOBS=n: compilers at once. CMAKE_OPTIONS: more options for each cmake. DOCS: folders with the licenses of the packages. Nothing is installed outside of .tools.
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; W=$ROOT/.tools/build; T=$ROOT/.tools/fast; mkdir -p $W; JOBS=${JOBS:-$(nproc)}
YOSYS=dd2fec0f2e74809bdc226985056185060eef277f; NEXTPNR=b6726e728eb819bf91b379c7bd0409922d94fc77; TRELLIS=8e1feb3a8f8740962c409f85dc2e90bc2b178306
G=(git -c user.name=la486 -c user.email=la486@localhost -c core.autocrlf=false)

get() {     # NAME COMMIT: the sources at that commit with our patches, once
  local s; s="$2 $(cat toolchain/$1/*.patch 2>/dev/null | sha256sum | cut -c1-16)"
  [ "$(cat $W/$1/.git/la486 2>/dev/null)" = "$s" ] && return
  [ ! -d $W/$1 ] || { echo "$W/$1 has other patches or is not complete: move it away"; exit 1; }
  git clone -q --filter=blob:none https://github.com/YosysHQ/$1.git $W/$1; git -C $W/$1 checkout -q -B la486 $2
  git -C $W/$1 submodule --quiet update --init --recursive --filter=blob:none
  [ ! -d toolchain/$1 ] || "${G[@]}" -C $W/$1 am -q $ROOT/toolchain/$1/*.patch
  echo "$s" > $W/$1/.git/la486; echo "$1: $s"
}
compile() { nice ninja -C $W/$1 -j $JOBS "${@:3}" > $W/$2.log 2>&1 || { grep -m5 -A8 "error\|FAILED" $W/$2.log; echo "see $W/$2.log"; exit 1; }; }

yosys() {   # LOG, FOLDER for the result, more compiler flags. AVX2, but no fused multiply-add: it would change results
  local f="-march=x86-64-v3 -ffp-contract=off -fmacro-prefix-map=$W/= $3" s
  cmake -S $W/yosys -B $W/yosys.o -G Ninja -DCMAKE_BUILD_TYPE=Release -DYOSYS_USE_BUNDLED_LIBS=ON -DYOSYS_ENABLE_UNIT_TESTS=OFF -DYOSYS_WITHOUT_TCL=ON \
    -DYOSYS_WITHOUT_LIBFFI=ON -DYOSYS_WITHOUT_READLINE=ON -DYOSYS_WITHOUT_EDITLINE=ON -DBUILD_SHARED_LIBS=OFF "-DCMAKE_C_FLAGS=$f" "-DCMAKE_CXX_FLAGS=$f" \
    "-DCMAKE_EXE_LINKER_FLAGS=-static-libstdc++ -static-libgcc" $CMAKE_OPTIONS > $W/$1.cmake.log 2>&1 || { tail -20 $W/$1.cmake.log; exit 1; }
  compile yosys.o $1
  mkdir -p $2/bin $2/lib/yosys $2/share; rm -rf $2/share/yosys; cp -rL $W/yosys.o/share $2/share/yosys; ln -sfn ../../share/yosys $2/lib/yosys/share
  strip -o $2/lib/yosys/yosys $W/yosys.o/yosys; strip -o $2/lib/yosys/yosys-abc $W/yosys.o/yosys-abc
  s=$(PATH=$PATH:/sbin; ldconfig -p 2>/dev/null | awk '/libjemalloc.so.2.*x86-64/ {print $NF; exit}'); s=${JEMALLOC:-$s}
  [ -z "$s" ] || cp -L $s $2/lib/
  cat > $2/bin/yosys <<'E'
#!/bin/bash
# yosys with jemalloc in place of the C library's allocator: about 15 % less time, the same result
D=$(dirname "$(dirname "$(readlink -f "$0")")"); [ ! -e $D/lib/libjemalloc.so.2 ] || export LD_PRELOAD=$D/lib/libjemalloc.so.2${LD_PRELOAD:+:$LD_PRELOAD}
exec $D/lib/yosys/yosys "$@"
E
  chmod +x $2/bin/yosys; $2/bin/yosys -V
}

train() {   # in the same folder: gcc finds the recording next to the object files
  mkdir -p $W/yosys.o; find $W/yosys.o -name '*.gcda' -delete
  yosys gen $W/gen "-fprofile-generate -fprofile-update=atomic"
  FAST=$W/gen TAG=_train synth/build.sh synth > $W/train.log 2>&1 || { tail -5 $W/train.log; exit 1; }
  yosys use $T "-fprofile-use -fprofile-correction -Wno-missing-profile -Wno-coverage-mismatch"
}

nextpnr() {
  cmake -S $W/prjtrellis/libtrellis -B $W/prjtrellis.o -G Ninja -DCMAKE_BUILD_TYPE=Release -DBoost_USE_STATIC_LIBS=OFF -DBUILD_ECPBRAM=OFF -DBUILD_ECPUNPACK=OFF \
    -DBUILD_ECPMULTI=OFF -DBUILD_ECPPLL=OFF $CMAKE_OPTIONS > $W/trellis.cmake.log 2>&1 || { tail -20 $W/trellis.cmake.log; exit 1; }
  compile prjtrellis.o trellis
  CXXFLAGS="$CXXFLAGS -fmacro-prefix-map=$W/=" cmake -S $W/nextpnr -B $W/nextpnr.o -G Ninja -DCMAKE_BUILD_TYPE=Release -DARCH=ecp5 -DECP5_DEVICES=85k -DBUILD_PYTHON=OFF -DBUILD_GUI=OFF -DUSE_IPO=ON \
    -DBoost_USE_STATIC_LIBS=ON -DTRELLIS_LIBDIR=$W/prjtrellis.o -DTRELLIS_DATADIR=$W/prjtrellis \
    "-DCMAKE_EXE_LINKER_FLAGS=-static-libstdc++ -static-libgcc" $CMAKE_OPTIONS > $W/nextpnr.cmake.log 2>&1 || { tail -20 $W/nextpnr.cmake.log; exit 1; }
  compile nextpnr.o nextpnr nextpnr-ecp5
  mkdir -p $T/bin; strip -o $T/bin/nextpnr-ecp5 $W/nextpnr.o/nextpnr-ecp5; $T/bin/nextpnr-ecp5 --version
}

pack() {
  local L=$T/licenses O=$ROOT/build/fast-tools A=la486-fast-tools-linux-x64.tar.xz f n
  rm -rf $L; mkdir -p $L $O
  for f in $(cd $W && ls -d yosys/COPYING yosys/abc/copyright.txt yosys/frontends/slang/lib/LICENSE yosys/libs/*/{COPYING*,LICENSE*} \
      yosys/libs/slang/external/*LICENSE* nextpnr/COPYING nextpnr/3rdparty/{json11,oourafft}/{LICENSE*,readme*} prjtrellis/COPYING prjtrellis/database/COPYING 2>/dev/null); do
    n=${f//\//-}; cp -rL $W/$f $L/$n
  done
  for n in libjemalloc2 libeigen3-dev 'libboost*-dev'; do
    f=$(ls -d $(printf "%s/$n/copyright " ${DOCS:-/usr/share/doc}) 2>/dev/null | head -1); [ -n "$f" ] || { echo "no license of $n in ${DOCS:-/usr/share/doc}"; exit 1; }
    cp -L "$f" "$L/$(basename "$(dirname "$f")")-copyright"
  done
  { echo "yosys $YOSYS"; echo "nextpnr $NEXTPNR"; echo "prjtrellis $TRELLIS"; echo "with the patches in toolchain/ of github.com/sigman78/la486:"
    (cd toolchain; sha256sum */*.patch); } > $T/VERSIONS
  tar -C $ROOT/.tools --owner=0 --group=0 --numeric-owner --sort=name --mtime=@$(git log -1 --format=%ct) -cf - fast | xz -9e -T0 > $O/$A
  (cd $O; sha256sum $A > SHA256SUMS; ls -la $A; cat SHA256SUMS)
}

[ ! -L $T ] || { echo "$T is a link to other tools: remove it first"; exit 1; }
case ${1:-all} in
all) get yosys $YOSYS; get prjtrellis $TRELLIS; get nextpnr $NEXTPNR; train; nextpnr ;;
yosys) get yosys $YOSYS; yosys yosys $T ;;
train) get yosys $YOSYS; train ;;
nextpnr) get prjtrellis $TRELLIS; get nextpnr $NEXTPNR; nextpnr ;;
pack) pack ;;
*) sed -n 2,8p $0; exit 1 ;;
esac
