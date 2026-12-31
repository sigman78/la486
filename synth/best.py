"""Which of nextpnr's reports r.N.json is the best: prints N. Every clock must reach its goal; then the one whose slowest
clock, against its goal, is the fastest. Says on stderr what the others are, and fails if none is good."""
import json, re, sys

need = dict(a.split("=") for a in sys.argv[1:] if "=" in a)     # CLOCK=MHZ: what it has to reach, if the goal was set higher
found = []
for name in [a for a in sys.argv[1:] if "=" not in a]:
    fmax = json.load(open(name))["fmax"]
    worst = min((v["achieved"] / float(need.get(clock.split("$")[-1], v["constraint"])), clock) for clock, v in fmax.items())
    found.append((worst, re.search(r"r\.(\w+)\.json$", name).group(1)))
if not found:
    sys.exit("best.py: no placement ended")
found.sort(reverse=True)
for (ratio, clock), n in found:
    print(f"seed {n}: {clock} at {100 * ratio:.1f} % of its goal", file=sys.stderr)
if found[0][0][0] < 1:
    sys.exit("best.py: no placement reaches all clocks")
print(found[0][1])
