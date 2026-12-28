#!/bin/bash
# KEYMOUSE.COM with FreeDOS and its mouse driver CTMOUSE, loaded in both orders, side by side: sim/tests/ctmouse.S presses keys and asks
# the driver where the mouse is. The start of DOS takes most of the time, about ten minutes.
#   usage: ctmouse.sh FD13LITE.img ctmouse.zip      (both: tools/make_card.py says where from)
IMG=$(realpath "$1"); ZIP=$(realpath "$2"); cd "$(dirname "$0")/.."; O=$PWD/build/sim/ctmouse; mkdir -p $O; dos/build.sh > /dev/null || exit 1
as --32 -o $O/t.o sim/tests/ctmouse.S && ld -m elf_i386 -Ttext=0x100 --oformat binary -o $O/KMTEST.COM $O/t.o || exit 1
python3 -I - "$IMG" "$ZIP" $O <<'P' || exit 1
import sys, zipfile
sys.path.insert(0, 'tools')
from make_card import read_fat16, name83, put, File, Disk
source, mbr, boot = read_fat16(open(sys.argv[1], 'rb').read()); out = sys.argv[3]
for order in ('KEYMOUSE CTMOUSE', 'CTMOUSE KEYMOUSE'):
    tree = {name83('KERNEL.SYS'): source[name83('KERNEL.SYS')], name83('COMMAND.COM'): source[name83('COMMAND.COM')]}
    put(tree, ['FDCONFIG.SYS'], File(b'SHELL=\\COMMAND.COM \\ /E:512 /P=\\FDAUTO.BAT\r\n'))
    put(tree, ['FDAUTO.BAT'], File(('@echo off\r\n' + '\r\n'.join(order.split()) + '\r\nKMTEST\r\n').encode()))
    put(tree, ['KEYMOUSE.COM'], File(open('build/dos/KEYMOUSE.COM', 'rb').read()))
    put(tree, ['KMTEST.COM'], File(open(out + '/KMTEST.COM', 'rb').read()))
    put(tree, ['CTMOUSE.EXE'], File(zipfile.ZipFile(sys.argv[2]).read('BIN/CTMOUSE.EXE')))
    open(f'{out}/{order[0]}.img', 'wb').write(Disk().image(tree, mbr, boot))
P
rm -rf build/sim/run_ctmouse[KC]              # an answer from the last time would end this one
for x in K C; do
  NAME=ctmouse$x sim/run.sh $O/$x.img 1008,16,63 +max_cycles=250000000 +capture_every=40000000 > $O/$x.txt 2>&1 & P=$!
  (until grep -aqs 'KMTEST: PASS\|KMTEST: FAIL' build/sim/run_ctmouse$x/build/console.txt || ! kill -0 $P 2>/dev/null; do sleep 3; done; sleep 2; kill $P 2>/dev/null) & J="$J $!"
done; wait $J; bad=0
for x in K C; do L=$(grep -ao 'KMTEST: .*' build/sim/run_ctmouse$x/build/console.txt | tr -d '\r'); echo "ctmouse $x: ${L:-no answer}"; [[ $L == *PASS* ]] || bad=1; done; exit $bad
