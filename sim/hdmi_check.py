"""Look at the runs of sim/hdmi.sh: the counters in sim.log, and the tones in sound.raw (1000 Hz at 20000 left, 450 Hz at 9000 right)."""
import array, math, re, sys
bad = 0
def check(ok, text):
    global bad
    bad += not ok
    print(("ok    " if ok else "WRONG ") + text)
def amplitude(x, f, fs=48000.0):
    n = len(x)
    c = sum(v * math.cos(2 * math.pi * f * i / fs) for i, v in enumerate(x)); s = sum(v * math.sin(2 * math.pi * f * i / fs) for i, v in enumerate(x))
    return 2 * math.hypot(c, s) / n
for name in ("25", "28", "dvi"):
    log = open(f"{sys.argv[1]}/{name}/sim.log").read()
    print(f"--- {name}\n" + "\n".join(l for l in log.splitlines() if l.startswith(("[tb]", "[hdmi]", "[dvi]"))))
    n = lambda p: float(re.search(p, log)[1])
    check(n(r"different (\d+)") == 0 and n(r"same (\d+)") >= 2, "every picture arrives as sent")
    check(n(r"bad symbols (\d+)") == 0 and n(r"sound errors (\d+)") == 0, "no broken symbol, guard band, preamble or packet")
    a = array.array("h", open(f"{sys.argv[1]}/{name}/sound.raw", "rb").read())
    if name == "dvi":
        check(n(r"islands (\d+)") == 0 and n(r"guard band (\d+)") == 0 and not a, "plain DVI: nothing of HDMI in it"); continue
    check(n(r"bare (\d+)") == 0, "every line starts with a guard band")
    rate, told = n(r"samples a second ([\d.]+)"), n(r"CTS \d+: ([\d.]+)")
    check(abs(rate - told) < 60 and abs(told - 48000) < 40, f"{rate:.0f} samples a second, {told:.0f} by the clock numbers")
    left, right = a[0::2], a[1::2]
    left, right = left[192:192 + 1920], right[192:192 + 1920]         # 40 ms: whole periods of both
    al, ar = amplitude(left, 1000), amplitude(right, 450)
    rest_l = math.sqrt(max(0, sum(v * v for v in left) / len(left) - al * al / 2))
    check(abs(al - 20000) < 300 and rest_l < 200, f"left: 1000 Hz at {al:.0f}, all else {rest_l:.0f}")
    rest_r = math.sqrt(max(0, sum(v * v for v in right) / len(right) - ar * ar / 2))
    check(abs(ar - 9000) < 150 and rest_r < 100, f"right: 450 Hz at {ar:.0f}, all else {rest_r:.0f}")
print("hdmi:", "FAIL" if bad else "PASS"); sys.exit(bad > 0)
