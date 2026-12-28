#!/bin/bash
# tools/send.py against RECV.COM in an emulated PC (sim/dos_send.py), ten cases at once. Half a minute.
# The emulated PC runs in real time: on a busy computer it falls behind and a case can fail ("byte came too fast"). Repeat it alone then.
# Needs the CPU emulator unicorn in build/dosvenv: uv venv build/dosvenv; VIRTUAL_ENV=build/dosvenv uv pip install unicorn
set -e
cd "$(dirname "$0")/.."; O=build/sim/dos_send; mkdir -p $O; dos/build.sh
[ -x build/dosvenv/bin/python ] || { uv venv -q build/dosvenv; VIRTUAL_ENV=build/dosvenv uv pip install -q unicorn; }
for c in ${@:-install tree spoiled deaf refuse fast fastspoiled fastdull get getfast}; do (timeout 140 build/dosvenv/bin/python sim/dos_send.py $O $c > $O/$c.txt 2>&1 || true) & done; wait
bad=0; for c in ${@:-install tree spoiled deaf refuse fast fastspoiled fastdull get getfast}; do grep '^ok\|^WRONG\|^dos_send\|stopped' $O/$c.txt | cut -c1-200; tail -1 $O/$c.txt | grep -q PASS || { bad=1; echo "dos_send $c: FAIL"; }; done; exit $bad
