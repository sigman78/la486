"""Do the netlist's block RAMs hold the BIOS and the boot settings? Simulation cannot tell: it reads the files itself.
usage: check_roms.py net.json rom.hex cfg.hex"""
import json, re, sys

net, rom_file, cfg_file = sys.argv[1:]


def words(name):
    return [int(w, 16) for w in re.sub(r"//.*", "", open(name).read()).split()]


rams = {}
for name, cell in json.load(open(net))["modules"]["ulx3s_pc"]["cells"].items():
    if cell["type"] == "DP16KD":
        rams.setdefault(re.sub(r"(\.\d+)+$", "", name), []).append(cell["parameters"])


def rows(ram):
    """A RAM of 512 x 36 as numbers: each INITVAL has 16 fields of 20 bits, 18 of them used, two to a row."""
    fields = []
    for i in range(64):
        value = int(re.sub("[^1]", "0", ram[f"INITVAL_{i:02X}"]), 2)
        fields += [value >> 20 * j & 0x3FFFF for j in range(16)]
    return [low | high << 18 for low, high in zip(fields[::2], fields[1::2])]


# The BIOS: as many bits set as in the file (yosys spreads it over RAMs of any shape)
want = sum(w.bit_count() for w in words(rom_file))
have = sum(v.count("1") for ram in rams["pc.loader.g_bram.rom"] for k, v in ram.items() if k.startswith("INITVAL"))
ok = want == have
print(f"BIOS: {have} bits set, {want} in {rom_file.split('/')[-1]}")

# The settings: every column of the file is a column of the RAM (yosys keeps one of those that are equal, no constant ones)
table = words(cfg_file)
kept = {tuple(r >> b & 1 for r in rows(ram)[: len(table)]) for ram in rams["pc.config_inst.table_rom"] for b in range(36)}
columns = {tuple(w >> b & 1 for w in table) for b in range(64)}
missing = [c for c in columns if 0 < sum(c) < len(c) and c not in kept]
print(f"settings: {len(columns)} different columns in {cfg_file.split('/')[-1]}, {len(missing)} missing")
sys.exit(0 if ok and not missing else "check_roms.py: the netlist does not hold the files")
