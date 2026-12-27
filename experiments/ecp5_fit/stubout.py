#!/usr/bin/env python3
"""Empty a Verilog module: keep its header, tie every output to 0. For size estimates only.
usage: stubout.py FILE.v MODULE [NEW_NAME]   rewrites MODULE in place, or appends the empty one as NEW_NAME"""
import re, sys
f, mod = sys.argv[1:3]; new = sys.argv[3] if len(sys.argv) > 3 else None
s = open(f).read()
a = re.search(rf'^module\s+{mod}\b', s, re.M).start()
h = re.compile(r'^\);', re.M).search(s, a).end()
e = re.compile(r'^endmodule', re.M).search(s, h).end()
head = re.sub(r'//.*', '', s[a:h])
outs = []
for d in re.split(r'\b(?=input\b|output\b|inout\b)', head)[1:]:
    m = re.match(r'output\s+(?:reg\b|wire\b)?\s*(?:signed\b)?\s*(?:\[[^\]]*\])?\s*([\w\s,]+)', d)
    if m: outs += re.findall(r'\w+', m.group(1))
head = re.sub(r'\boutput(\s+)reg\b', r'output\1', head)
stub = head + '\n' + ''.join(f'assign {o} = 0;\n' for o in outs) + 'endmodule'
if new: s += '\n' + stub.replace(f'module {mod}', f'module {new}', 1) + '\n'
else: s = s[:a] + stub + s[e:]
open(f, 'w').write(s)
print(f'{new or mod}: {len(outs)} outputs tied to 0')
