# la486

A 486-class DOS PC on the [ULX3S](https://github.com/emard/ulx3s) (Lattice ECP5-85F, 32 MB SDRAM), as a port of an
existing FPGA 486. Wanted: picture and sound, keyboard, a mouse if it is cheap, and DOS games.

**State:** the PC without x87 boots FreeDOS in simulation, on a model of the board's SDRAM. Nothing runs on the board yet.
[docs/feasibility.md](docs/feasibility.md) has the answer to "does it fit, how fast, from which project, and in what order".

## Layout

| Path | What |
|---|---|
| `docs/feasibility.md` | requirements, the two candidates, measured size and speed on the ECP5, risks, plan |
| `experiments/ecp5_fit/` | the scripts behind the measurements |
| `patches/` | our changes to open486, one patch a subject |
| `rtl/mem/line_port.sv` | the SDRAM adapter: open486's cache lines on one side, `sdram_ctrl` on the other |
| `rtl/pccfpga/` | the SDRAM controller and helpers, unchanged from `../pccfpga` (MIT) |
| `rtl/cpu/c3_nofpu.v` | the empty module that stands where the x87 was |
| `sim/` | the whole PC in Verilator, the SDRAM model, our tests |
| `scripts/fetch_upstream.sh` | clones the upstream projects at the versions that were measured |
| `scripts/lean.sh` | empties the blocks that do not fit the chip, for synthesis and simulation alike |
| `scripts/open486.sh` | makes `build/open486`, upstream plus our patches; `save` writes commits made there back to `patches/` |
| `third_party/`, `build/`, `tmp/` | upstream clones, build results and scratch files, not in git |

## Simulate the PC

The PC as it will be built for the board: without the blocks that do not fit (`scripts/lean.sh`; `FULL=1` before `build.sh` and `run.sh`
keeps them), no x87, 30 MB of RAM and the video memory in one 32 MB SDRAM, 64 KB L2, 40 MHz. Needs Verilator,
Python 3 (with Pillow for the screenshots) and GNU `as` / `ld`.

```bash
sim/unit.sh             # the SDRAM adapter alone, random traffic
sim/build.sh            # the PC -> build/sim/obj/Vtb_sysbios
sim/run.sh nofpu        # how the CPU behaves without x87
sim/run.sh memmap       # the memory map
sim/run.sh disktest     # open486's BIOS disk test
sim/freedos.sh FD13LITE.img     # FreeDOS 1.3 to its prompt, with two typed commands (12 minutes)
sim/run.sh DISK.img 65,16,63 +capture_at=200000000     # boot a disk image, screenshot after 200 M clocks
```

A run leaves its console text, log and screenshots in `build/sim/run_NAME/`. One second of PC time takes about 3 minutes.

## Repeat the measurements

Needs yosys (with the slang plugin), nextpnr-ecp5 and Python 3 on the `PATH`. Nothing is installed system-wide: the OSS CAD Suite
of a sibling project (`../pvrfpga/scripts/env.sh`) was used.

```bash
scripts/fetch_upstream.sh
experiments/ecp5_fit/synth.sh core3_nofpu       # -> tmp/fit/core3_nofpu/stat.txt
experiments/ecp5_fit/pnr.sh core3_nofpu 1 60    # seed 1, asking for 60 MHz
python3 experiments/ecp5_fit/critpath.py tmp/fit/core3_nofpu/r1.json
```

`soc_la486` instead of `core3_nofpu` is the whole lean PC as it is simulated: about 4 minutes to synthesize, 15 or more to place, and
`core3_la486` its CPU. The other names are the first estimates: upstream's sources with an empty x87, not working designs.
