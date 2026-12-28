# Faster tools for building the bitstream

`FAST=1 synth/build.sh` makes la486's bitstream in about 10 minutes instead of an hour, on a PC with 16 cores. It needs a patched yosys and
nextpnr. This is optional and experimental: without `FAST=1` the usual tools do the work.

| Step | Usual tools | Patched |
|---|---|---|
| yosys | 191 s | 110 s |
| Placement | 425 s | 187 s |
| Routing | 2,967 s | 255 s |
| CPU clock, 37.5 MHz needed | 42.4 MHz | 39.6 MHz |

Times on a Ryzen 9 7950X, one placement of the usual tools beside eight others, so they show the size of the gain only. The clocks are the
median of nine routings and of five races. Of five sets of six seeds four were ready within 10 minutes, one would take 12.

## Get them

Built for Linux on x86-64 with AVX2 and glibc 2.38 or newer (Ubuntu 24.04, Debian 13, Fedora 39): the archive of the
[release `fast-tools-1`](https://github.com/sigman78/la486/releases/tag/fast-tools-1). In la486's folder:

```bash
mkdir -p .tools && tar -C .tools -xf la486-fast-tools-linux-x64.tar.xz       # -> .tools/fast
FAST=1 synth/build.sh                                                       # -> build/ulx3s_fast/ulx3s_pc.bit
```

Or from the sources, in about 17 minutes; the first lines of the script name the packages it needs:

```bash
toolchain/build.sh
```

`ecppack` still comes from the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build). Six placements at once need about 12 GB of memory;
`SEEDS="1 2 3"` runs fewer.

## What the patches do

`yosys/`, for yosys 0.72+30, commit `dd2fec0f2`. The circuit is the same as without them, checked cell by cell on la486.

| Patch | What |
|---|---|
| 0001 | `memory_libmap` makes its index of all wires only for a memory that needs it: 17 s to 2 s |
| 0002 | `share` makes one index of the module, not one for each check: 17 s to 3 s |
| 0003 to 0005 | `opt_expr` looks up and allocates less |

The build adds gcc's profile of a real run (PGO) and the allocator jemalloc.

`nextpnr/`, for nextpnr 0.11.1, commit `b6726e72`:

| Patch | What |
|---|---|
| 0001 to 0005 | `router1` rips up less; by DatanoiseTV, nextpnr's [pull request 1827](https://github.com/YosysHQ/nextpnr/pull/1827) |
| 0006 | a setting to repeat a routing from a saved placement, for measurements |
| 0007 | the router `fast`: `router1` with the same result in less time |
| 0008 | the router `neg`: nets may share wires at first, and each round the shared ones cost more, until none is left. It uses up to 16 threads, the result does not depend on their number |
| 0009 | the placer HeAP finds legal places faster |
| 0010, 0011 | `--parallel-refine` and the timing analysis are faster, and the same seed gives the same result |

`neg` and `fast` are for the ECP5 only. Besides la486 they were tried on one other design, of 17,000 cells: ready in 45 s in place of 150 s, with a clock 2 to 12 % lower. nextpnr's own checks look at every
result, and la486 built this way runs on the board.

The patches are not part of yosys or nextpnr; please do not report problems with these builds there. Their licenses are those of the projects
they change (ISC).

## The race

`synth/race.py` places and routes six seeds side by side. As soon as four of them have routed six rounds, the two with the fewest shared wires go on
with all processors, and the first that reaches all clocks wins. So the fastest clock is not looked for: the router
stops as soon as the goals are met. `GOAL=40` asks for a CPU clock of 40 MHz and so leaves some margin; `SEEDS="7 8 9 10 11 12"` tries others.
