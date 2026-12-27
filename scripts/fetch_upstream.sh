#!/bin/bash
# Clone the upstream projects at the versions docs/feasibility.md was written against -> third_party/ (not in git)
set -e
cd "$(dirname "$0")/.." && mkdir -p third_party && cd third_party
get() { [ -d "$2" ] || git clone -q "https://github.com/$1/$2.git"; git -C "$2" checkout -q "$3"; echo "$2 at $3"; }
get open486 open486_fpga f4f72e6e9ff503c483c751852e9667ee102e61e0
get nand2mario z486 cf3399dd1d6fd7a3af9c6cc45607d7bdb4cc5078
get nand2mario z486_MiSTer 9134617881cc85bea74f92551117763c2e634793
