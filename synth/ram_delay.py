#!/usr/bin/env python3
"""The block RAMs' delay for abc9: ram_delay.py CELLS_SIM_ECP5.V BRAMS_MAP_16KD.V DELAY_PS -> ram_box.v, ram_in.v, ram_out.v in this folder.

yosys knows no delay for the ECP5's block RAM (DP16KD), so abc9 takes its outputs for registers and saves area on the design's slowest paths. As arrival
time in the cell's model it gets lost on the way to abc. A box with that delay behind each output does not: ram_in.v puts the boxes in, ram_box.v is what
abc9 knows of them, ram_out.v takes them out again. The RAM is 5.6 ns slow; 2300 ps fit abc9 -W 300, which makes its wires shorter than ours, too, and more would cost area."""
import re, sys

cells, brams = (open(f).read() for f in sys.argv[1:3])
ports_text, body = re.search(r"module DP16KD\((.*?)\);(.*?)endmodule", cells, re.S).groups()
# only the settings that yosys's own mapping gives: nextpnr takes no others, not even with their default values
used = set(re.findall(r"\.([A-Z][A-Z0-9_]*)\s*\(", brams))
ports = list(dict.fromkeys(re.findall(r"\b(?:DI|AD|CE|OCE|CLK|WE|RST|CS|DO)[AB]\d*\b", ports_text)))
settings = [(re.search(r"(\w+) *=", p)[1], p) for p in re.findall(r"parameter [^;]*;", body)]
settings = [(n, p) for n, p in settings if n in used or n.startswith("INITVAL")]
outs, ins = [p for p in ports if p.startswith("DO")], [p for p in ports if not p.startswith("DO")]
with open("ram_in.v", "w") as f:
    f.write(f"module DP16KD(input {', '.join(ins)}, output {', '.join(outs)});\n" + "".join(f"    {p}\n" for _, p in settings))
    f.write(f"    wire {', '.join('q_' + p for p in outs)};\n    DP16KD #({', '.join(f'.{n}({n})' for n, _ in settings)}) _TECHMAP_REPLACE_ (")
    f.write(", ".join([f".{p}({p})" for p in ins] + [f".{p}(q_{p})" for p in outs]) + ");\n")
    f.write("".join(f"    LA486_RAMQ b_{p} (.I(q_{p}), .O({p}));\n" for p in outs) + "endmodule\n")
open("ram_box.v", "w").write(f"(* abc9_box, blackbox *)\nmodule LA486_RAMQ(input I, output O);\n    specify\n        (I => O) = {int(sys.argv[3])};\n    endspecify\nendmodule\n")
open("ram_out.v", "w").write("module LA486_RAMQ(input I, output O); assign O = I; endmodule\n")
