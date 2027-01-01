"""Another BIOS in a design that is already placed and routed: the same circuit and timing, seconds in place of the whole build.
usage: new_bios.py packed.json ROUTED.config rom.hex NEW.config      (synth/build.sh bios does it all)
packed.json is the routed netlist once more from nextpnr --pack-only --write: with the numbers that the RAMs have in ROUTED.config."""
import json, re, sys

packed, routed, rom_file, out = sys.argv[1:]
DEPTH, WIDTH = 2048, 9                                 # yosys makes 43 RAMs of 2048 x 9 of the BIOS's 24576 x 32 bits:
COLUMNS = 24576 // DEPTH * 32                          # bit b of word w is column w // 2048 * 32 + b, at address w % 2048

words = [int(w, 16) for w in re.sub(r"//.*", "", open(rom_file).read()).split()]
assert len(words) == 24576, f"{rom_file}: {len(words)} words"


def before(ram):
    """What the netlist's RAM holds: each INITVAL has 16 fields of 20 bits, with two times 9 of them used."""
    values = [int(re.sub("[^1]", "0", ram[f"INITVAL_{i:02X}"]), 2) for i in range(64)]
    return tuple(v >> 20 * j + half & 511 for v in values for j in range(16) for half in (0, 9))


def after(n):
    columns = range(n * WIDTH, min((n + 1) * WIDTH, COLUMNS))
    return tuple(sum((words[c // 32 * DEPTH + a] >> c % 32 & 1) << i for i, c in enumerate(columns)) for a in range(DEPTH))


(design,) = json.load(open(packed))["modules"].values()
rams = {n: c for n, c in design["cells"].items() if c["type"] == "DP16KD"}
number = {n: int(c["attributes"]["WID"], 2) for n, c in rams.items()}
bios = {n: int(n.rsplit(".", 1)[1]) for n in rams if n.startswith("pc.loader.g_bram.rom.0.")}
assert sorted(bios.values()) == list(range(-(-COLUMNS // WIDTH))), "yosys has made something else of the BIOS"

text = open(routed).read()
blocks = {int(m[1]): m for m in re.finditer(r"\.bram_init (\d+)\n((?:[0-9a-f ]+\n)+)", text)}
assert sorted(blocks) == sorted(number.values()) and all(
    tuple(int(v, 16) for v in blocks[number[n]][2].split()) == before(c["parameters"]) for n, c in rams.items()), \
    f"{routed} does not have the RAMs of {packed}: are they of the same build?"

new = {number[n]: after(i) for n, i in bios.items() if after(i) != before(rams[n]["parameters"])}
for i in sorted(new, key=lambda i: -blocks[i].start()):                       # from the end: the places before it stay
    lines = [" ".join(f"{v:03x}" for v in new[i][j:j + 8]) + "\n" for j in range(0, DEPTH, 8)]
    text = text[:blocks[i].start(2)] + "".join(lines) + text[blocks[i].end(2):]
open(out, "w").write(text)
print(f"{len(new)} of the BIOS's {len(bios)} RAMs are new")
