#!/usr/bin/env python3
"""Make an out-of-context wrapper: every input of a module comes from a shift register and every output is
registered and folded into one pin, so nextpnr can place and time the module alone on a few pins.
Debug outputs (dbg_*, hw_dbg_*) stay open, so that logic only they use is removed. Inouts become pins.

usage: mkwrap.py ports.json module out.v clk[,port:pin...] [PARAM=VALUE ...]
A clock port gets its own pin or the one named; the wrapper's registers use the first. ports.json: `yosys ... write_json`."""
import json
import re
import sys

src, mod, out, clks = sys.argv[1:5]
params = sys.argv[5:]
clkmap = [c.split(":") if ":" in c else [c, c] for c in clks.split(",")]     # port:pin
clks = [p for p, _ in clkmap]
mods = json.load(open(src))["modules"]
m = next(v for k, v in mods.items() if k.lstrip("\\") == mod or k.startswith("$paramod") and f"\\{mod}" in k)
ins, outs, ios = [], [], []
for name, p in m["ports"].items():
    if name in clks or p["direction"] == "output" and re.match(r"(hw_)?dbg_", name):
        continue
    {"input": ins, "output": outs, "inout": ios}[p["direction"]].append((name, len(p["bits"])))
ni, no = sum(w for _, w in ins), sum(w for _, w in outs)
c0 = clkmap[0][1]
pins = list(dict.fromkeys(q for _, q in clkmap))
w = ["module ooc_wrap(" + "".join(f"input {c}, " for c in pins) + "".join(f"inout [{k-1}:0] {n}, " for n, k in ios) + "input si, output reg so);",
     f"reg [{ni-1}:0] sr; always @(posedge {c0}) sr <= {{ sr[{ni-2}:0], si }};",
     f"wire [{no-1}:0] o; reg [{no-1}:0] oq; always @(posedge {c0}) oq <= o;",
     f"reg [{no-1}:0] os; reg [15:0] ld; always @(posedge {c0}) begin ld <= {{ ld[14:0], ~|ld[14:0] }};",
     f"  os <= ld[15] ? oq : {{ os[{no-2}:0], 1'b0 }}; so <= os[{no-1}]; end"]
con = [f".{p}({q})" for p, q in clkmap] + [f".{n}({n})" for n, _ in ios]
for lst, sig in ((ins, "sr"), (outs, "o")):
    i = 0
    for n, k in lst:
        con.append(f".{n}({sig}[{i+k-1}:{i}])")
        i += k
par = f" #({', '.join('.%s(%s)' % tuple(p.split('=')) for p in params)})" if params else ""
w += [f"{mod}{par} dut (" + ",\n  ".join(con) + ");", "endmodule", ""]
open(out, "w").write("\n".join(w))
print(f"{mod}: {ni} input bits, {no} output bits, {sum(k for _, k in ios)} inout; the wrapper: {ni+2*no+17} FFs, ~{no} LUTs")
