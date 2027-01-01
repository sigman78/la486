#!/usr/bin/env python3
"""Make a run of GFXBENCH the new 100 points:  dos/gfxbench/reference.py GFXBENCH.LOG 'PC and version' > dos/gfxbench/reference.h

The log has to be of a whole run, all three modes. Build again afterwards. Scores of before and after do not compare."""
import re, sys

rates, mode = {}, -1
for line in open(sys.argv[1], encoding='ascii', errors='replace'):
    if line.startswith('['):
        mode += 1
    row = re.match(r'(.{24})\s*([\d.]+) \S+/s\s', line)
    if row and mode >= 0:
        rates.setdefault(row[1].rstrip(), [0, 0, 0])[mode] = float(row[2])
if mode != 2 or not rates:
    sys.exit('Not the log of a whole run')
print(f'/* Rates a second of the PC whose score is 100. Written by reference.py. 0: no such test in this mode. */\n#define REFERENCE "{sys.argv[2]}"')
for name, three in rates.items():
    print('{' + f'"{name}",'.ljust(26) + '{' + ', '.join(f'{v:.10g}' for v in three) + '}},')
