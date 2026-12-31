# For nextpnr's --pre-place: the block RAMs of the CPU's level 1 caches and of its decoder side by side in one row of block RAMs (y = 46, sites 5 to 51 of
# 52). The placer spreads them over the chip, and the paths from the tags to the load data are the slowest ones. By their names in the netlist; one that is
# missing stops nextpnr. In the row: instruction cache (data, control), data cache (data and tag of each way together), microcode.
import os, re, sys
ROW, FIRST = 46, 5
GROUPS = [r"cpu\.mem\.icache\.ram(\d)\.0\.(\d+)$", r"cpu\.mem\.icache\.ctl\.(\d)\.(\d+)$", r"cpu\.mem\.way\[(\d)\]\.(?:dt|tg)\.0\.(\d+)$",
          r"cpu\.dec\.()().*DP16KD_DO[AB]\d*(?:_\d+)?$"]
sites = []
for bel in ctx.getBels():
    if ctx.getBelType(bel) == "DP16KD":
        at = ctx.getBelLocation(bel)
        if at.y == ROW:
            sites.append((at.x, at.z, bel))
sites = [bel for _, _, bel in sorted(sites, key=lambda s: s[:2])][FIRST:]
rams, done = [(n, c) for n, c in ctx.cells if c.type == "DP16KD"], 0
for group in GROUPS:
    found = sorted((([int(v or 0) for v in m.groups()], n, c) for n, c in rams for m in [re.search(group, n)] if m), key=lambda f: f[:2])
    if not found or done + len(found) > len(sites):
        print("floor.py: no block RAM is named like", group, "or the row is full", file=sys.stderr); sys.stderr.flush(); os._exit(1)
    for _, _, c in found:
        c.setAttr("BEL", sites[done]); done += 1
print(f"floor.py: {done} block RAMs in row {ROW}", file=sys.stderr)
