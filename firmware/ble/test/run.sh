#!/bin/bash
# The parts of the firmware that need no ESP32, and tools/ble.py, on this computer: a few seconds
set -e
cd "$(dirname "$0")"; O=../../../build/ble; mkdir -p $O
for t in hid:hid_map pad:pad; do cc -std=c11 -Wall -Wextra -g -fsanitize=address,undefined -o $O/test_${t%:*} test_${t%:*}.c ../main/${t#*:}.c; done
python3 test_tool.py & T=$!
$O/test_hid
$O/test_pad
wait $T
