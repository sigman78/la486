#!/bin/bash
# BLE.COM against a model of the Bluetooth receiver in an emulated PC (sim/dos_ble.py). Seconds. Needs unicorn, as sim/dos_send.sh does.
set -e
cd "$(dirname "$0")/.."; dos/build.sh > /dev/null
[ -x build/dosvenv/bin/python ] || { uv venv -q build/dosvenv; VIRTUAL_ENV=build/dosvenv uv pip install -q unicorn; }
build/dosvenv/bin/python sim/dos_ble.py build/dos/BLE.COM
