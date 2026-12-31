#!/bin/bash
# The parts of the firmware that need no ESP32, and tools/ble.py, on this computer: a few seconds
set -e
cd "$(dirname "$0")"; O=../../../build/ble; mkdir -p $O
cc -std=c11 -Wall -Wextra -g -fsanitize=address,undefined -o $O/test_hid test_hid.c ../main/hid_map.c
python3 test_tool.py & T=$!
$O/test_hid
wait $T
