import sys, struct, math
d = open(sys.argv[1], "rb").read(); s = [v[0] for v in struct.iter_unpack("<hh", d[:len(d) // 4 * 4])][-1920:]          # the last 40 ms, left
n = len(s); a = lambda f: 2 * abs(sum(v * complex(math.cos(6.2831853 * f * i / 48000), math.sin(6.2831853 * f * i / 48000)) for i, v in enumerate(s))) / n
print(f"{len(d) // 4} samples; the last {n}: {min(s)} to {max(s)}, 1 kHz {a(1000):.0f}, 3 kHz {a(3000):.0f}, 1.7 kHz {a(1700):.0f}")
ok = n == 1920 and 7300 < a(1000) < 8200 and a(1700) < 100; print("speaker:", "PASS" if ok else "FAIL"); sys.exit(not ok)
