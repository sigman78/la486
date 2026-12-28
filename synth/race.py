#!/usr/bin/env python3
"""Place and route several seeds at once; after some rounds of routing only the two most promising go on, with all processors.

    race.py "1 2 3 4 5 6" -- nextpnr-ecp5 OPTIONS...      in the folder with the netlist -> pnr.N.log, r.N.json, N.config, winner

For a nextpnr with the router "neg" (synth/build.sh, FAST=1). It counts the wires that several nets still share: the fewer after
round 6, the sooner a seed is done. Seeds that miss a clock already then come last, as that is up to the placement. The choice is made as
soon as four seeds have come so far. The first one that ends with all clocks at their goals is the winner, and its number is in the file
`winner`. LIMIT=seconds: give up after that time. Only processes started here are stopped."""
import json, os, signal, subprocess, sys, time

KEEP, ROUND, ENOUGH, MOST = 2, 6, 4, 16                        # MOST: threads one router can use
split = sys.argv.index("--")
seeds, command = sys.argv[1].split(), sys.argv[split + 1:]
threads, limit, begin = os.cpu_count() or 4, float(os.environ.get("LIMIT") or 4000), time.monotonic()
running = {}


def say(text):
    print(f"{time.monotonic() - begin:6.0f} s  {text}", flush=True)


def share_threads():
    for n in running:
        with open(f"{n}.threads.new", "w") as f:
            f.write(str(max(1, min(MOST, threads // len(running)))))
        os.replace(f"{n}.threads.new", f"{n}.threads")         # the router reads it before each round


def stop(some, why=None):
    for n in some:
        running[n].terminate()
    for n in some:
        running.pop(n).wait()
        if why:
            say(f"seed {n} stopped: {why}")


def after_round(n):
    """The wires still shared after round ROUND, and the worst slack then in ps; None before that."""
    try:
        with open(f"pnr.{n}.log", errors="replace") as f:
            for line in f:
                cell = line[5:].split("|")                     # the router's table has 16 columns, its first is the round
                if line.startswith("Info:") and len(cell) == 17 and cell[0].strip() == str(ROUND):
                    return int(cell[6]), float(cell[15])
    except FileNotFoundError:
        pass


def clocks(n):
    """Each clock of the finished seed with its goal, both in MHz."""
    with open(f"r.{n}.json") as f:
        return {c: (v["achieved"], v["constraint"]) for c, v in json.load(f)["fmax"].items()}


def race():
    chosen = len(seeds) <= KEEP
    while running:
        time.sleep(0.5)
        if time.monotonic() - begin > limit:
            stop(list(running), "out of time")
        for n in [n for n, p in running.items() if p.poll() is not None]:
            if running.pop(n).returncode or not os.path.exists(f"r.{n}.json"):
                say(f"seed {n} failed, see pnr.{n}.log")
            else:
                found = clocks(n)
                say(f"seed {n} done: " + ", ".join(f"{c.split('$')[-1]} {mhz:.1f}" for c, (mhz, _) in found.items()))
                if all(mhz >= goal for mhz, goal in found.values()):
                    stop(list(running), f"seed {n} is done")
                    return n
                say(f"seed {n} misses a clock")
            share_threads()
        if not chosen:
            there = {n: r for n in running if (r := after_round(n))}
            if there and len(there) >= min(len(running), ENOUGH):
                chosen = True
                order = sorted(there, key=lambda n: (there[n][1] < 0, there[n][0], int(n)))
                say(f"shared wires after round {ROUND}: " + ", ".join(f"seed {n}: {there[n][0]}" for n in order))
                stop([n for n in running if n not in there], "late")
                stop(order[KEEP:], "behind")
                share_threads()


signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))         # so that the seeds end with this program
for old in ["winner"] + [name for n in seeds for name in (f"pnr.{n}.log", f"r.{n}.json", f"{n}.config")]:
    if os.path.exists(old):
        os.remove(old)
try:
    for n in seeds:
        with open(f"{n}.out", "w") as out:
            running[n] = subprocess.Popen(["nice"] + command + ["--seed", n, "--parallel-refine", "--router", "neg",
                "--setting", f"neg/threads={min(MOST, threads)}", "--setting", f"neg/threadsFile={n}.threads",
                "--report", f"r.{n}.json", "--textcfg", f"{n}.config", "-q", "-l", f"pnr.{n}.log"], stdout=out, stderr=out)
    share_threads()
    say(f"seeds {' '.join(seeds)} are being placed")
    winner = race()
finally:
    stop(list(running))
if not winner:
    sys.exit("race.py: no seed reached all clocks. Try others: SEEDS=\"7 8 9 10 11 12\"")
with open("winner", "w") as f:
    f.write(winner + "\n")
say(f"seed {winner} wins")
