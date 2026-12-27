#!/usr/bin/env python3
"""Print the worst path of a nextpnr --report JSON: logic and routing share, and the nets it runs through."""
import json
import sys

r = json.load(open(sys.argv[1]))
for clk, f in r["fmax"].items():
    print(f"{clk}: {f['achieved']:.1f} MHz (asked {f['constraint']:.0f})")
for name, u in r["utilization"].items():
    if u["used"] and name in ("TRELLIS_COMB", "TRELLIS_FF", "TRELLIS_RAMW", "DP16KD", "MULT18X18D"):
        print(f"  {name:13} {u['used']:6} / {u['available']}  {100*u['used']/u['available']:.0f}%")
p = max(r["critical_paths"], key=lambda c: sum(s["delay"] for s in c["path"]) if c["from"] == c["to"] else 0)["path"]
logic = sum(s["delay"] for s in p if s["type"] in ("logic", "clk-to-q", "setup"))
route = sum(s["delay"] for s in p if s["type"] == "routing")
print(f"worst path: {logic+route:.1f} ns = {logic:.1f} logic ({sum(s['type']=='logic' for s in p)} cells) + {route:.1f} routing")
for s in p:
    if s["type"] == "routing":
        print(f"  {s['delay']:5.2f} {s.get('net','')[:110]}")
