# la486

A 486-class DOS PC on the [ULX3S](https://github.com/emard/ulx3s) (Lattice ECP5-85F, 32 MB SDRAM), as a port of an
existing FPGA 486. Wanted: picture and sound, keyboard, a mouse if it is cheap, and DOS games.

**State:** research only, nothing runs on the board yet. [docs/feasibility.md](docs/feasibility.md) has the answer to
"does it fit, how fast, from which project, and in what order".

## Layout

| Path | What |
|---|---|
| `docs/feasibility.md` | requirements, the two candidates, measured size and speed on the ECP5, risks, plan |
| `experiments/ecp5_fit/` | the scripts behind the measurements |
| `scripts/fetch_upstream.sh` | clones the upstream projects at the versions that were measured |
| `third_party/`, `tmp/` | upstream clones and scratch files, not in git |

## Repeat the measurements

Needs yosys (with the slang plugin), nextpnr-ecp5 and Python 3 on the `PATH`. Nothing is installed system-wide: the OSS CAD Suite
of a sibling project (`../pvrfpga/scripts/env.sh`) was used.

```bash
scripts/fetch_upstream.sh
experiments/ecp5_fit/synth.sh core3_nofpu       # -> tmp/fit/core3_nofpu/stat.txt
experiments/ecp5_fit/pnr.sh core3_nofpu 1 60    # seed 1, asking for 60 MHz
python3 experiments/ecp5_fit/critpath.py tmp/fit/core3_nofpu/r1.json
```

`soc_min` instead of `core3_nofpu` is the whole PC in the lean form the report recommends: about 4 minutes to synthesize, 15 or more to
place. These builds measure size and speed. They are not working designs: the x87 and the dropped blocks are replaced by empty modules.
