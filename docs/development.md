# Development

How to simulate, build and test la486. The [README](../README.md) has the short way to a running board, the [guide](guide.md) tells how to use it.

## Layout

| Path | What |
|---|---|
| `patches/` | the changes to open486, one patch a subject |
| `rtl/top/` | the board's top level: clocks, resets, picture and sound |
| `rtl/mem/line_port.sv` | the SDRAM adapter between open486's cache lines and the SDRAM controller |
| `rtl/pccfpga/` | SDRAM controller, DVI output, PLLs and helpers from [pccfpga](https://github.com/sigman78/pccfpga) |
| `rtl/test/` | small bitstreams that test picture and sound, or the USB port, alone |
| `synth/` | the build script, the pin file, a check of the memories' contents |
| `sim/` | the PC and the whole board in Verilator, models of SDRAM, monitor and USB devices, tests |
| `dos/` | DOS programs: the receiver for `tools/send.py`, the keyboard port's logger, one that hides missing VESA modes (up to v0.2) |
| `tools/` | programs for the computer at the other end of the USB cable |
| `scripts/` | fetch open486, apply the patches, prepare its sources for yosys |
| `experiments/ecp5_fit/` | the measurements behind the [plan](plan.md) |

`third_party/`, `build/` and `tmp/` are made by the scripts and are not in git. `scripts/open486.sh` makes `build/open486`, a clone with one
commit per patch; `scripts/open486.sh save` writes commits made there back to `patches/`.

## Simulate the parts

```bash
sim/unit.sh             # the SDRAM adapter, random traffic
sim/usb.sh              # the USB host against model keyboards and mice
sim/ble.sh              # the Bluetooth receiver's line against a model of the ESP32-C6
sim/dos_ble.sh          # BLE.COM in an emulated PC (needs uv as well)
sim/usb_test.sh         # the USB recorder
sim/hdmi.sh             # picture and sound over HDMI, decoded by a model monitor
sim/dos_send.sh         # tools/send.py and its DOS half in an emulated PC (needs uv, for the CPU emulator unicorn);
                        # it runs in real time, so not beside a build
```

## Simulate the PC

Without the blocks that do not fit the chip; `FULL=1` before both scripts keeps them. One second of PC time takes 3 to 5 minutes.

```bash
sim/build.sh
sim/run.sh nofpu                # the CPU without x87
sim/run.sh memmap               # the memory map
sim/run.sh disktest             # open486's BIOS disk test
sim/freedos.sh FD13LITE.img     # FreeDOS to its prompt, with two typed commands
sim/keymouse.sh                 # the keyboard as a mouse, without DOS; BOARD=1: with a USB keyboard on the simulated board
sim/ctmouse.sh FD13LITE.img ctmouse.zip                # the same with FreeDOS and its mouse driver
sim/run.sh DISK.img 65,16,63 +capture_at=200000000     # any disk image, with a screenshot after 200 M clocks
```

Console text, log and screenshots go to `build/sim/run_NAME/`.

## Simulate the board

The bitstream's own sources, from the 25 MHz oscillator to the pins. A model monitor decodes the four HDMI pairs and compares the picture
with what the PC sent.

```bash
sim/ulx3s.sh build
sim/ulx3s.sh screen +ms=140 +see_from=74                 # the BIOS screen -> build/ulx3s/sim/run_screen/at_140.png
printf '175 00 4c\n' > del.txt                           # Del on a USB keyboard: ms to wait, modifiers, HID key
sim/ulx3s.sh usb +ms=260 +see_from=225 +usb_keys=del.txt # opens Setup; +ble_keys= the same over Bluetooth
sim/ble_board.sh                                         # BLE.COM on the board, with a model of the ESP32-C6
sim/pad_board.sh                                         # a Bluetooth gamepad at the game port
sim/ulx3s.sh tone +ms=135 +see_from=78 +hdmi +tone       # a 1 kHz tone over HDMI -> sound.raw
```

`sim/hwclock.sh` tests the clock chip and the settings in the flash. `sim/vgamodes.sh` shows the modes that programs make themselves by the VGA's
registers: 320x240 (mode X), 320x400, 360x480, 256x256 and others, a split screen, and colours changed on every line. `sim/svga.sh` checks every pixel of
the VESA modes 101h and 111h, through the window and the linear frame buffer, while the CPU keeps the memory busy.

`sim/tests/hostport.S`, `sim/tests/speaker.S` and `sim/tests/opl.S` test the fast serial port, the PC speaker and the OPL3 this way; their
first lines say how.

## Build

You need yosys with the slang plugin, nextpnr-ecp5, ecppack and openFPGALoader (all in the
[OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)); Python 3 and GNU binutils.

```bash
synth/build.sh          # yosys, then nextpnr with four seeds -> build/ulx3s/ulx3s_pc.bit
openFPGALoader -b ulx3s build/ulx3s/ulx3s_pc.bit        # until power-off
```

yosys takes 4 minutes, nextpnr from 20 minutes to more than an hour with 2 GB of memory per seed. `SEEDS="1 2"` runs fewer of them,
`LIMIT=10800` gives them more seconds, and `synth`, `place` or `pack` as argument runs one stage.

`FAST=1 synth/build.sh` is an optional way that takes about 10 minutes on a PC with 16 cores -> `build/ulx3s_fast/ulx3s_pc.bit`. It uses the patched
yosys and nextpnr of [ecp5-fast-tools](https://github.com/sigman78/ecp5-fast-tools), version 1; its quick start installs them where the script looks.

It races six seeds, which needs about 12 GB of memory (`SEEDS="1 2 3"` runs fewer), and stops as soon as one reaches the CPU's 37.5 MHz. `GOAL=40`
asks for more: 41.1 MHz, in 9 minutes.

`MHZ=50 FAST=1 synth/build.sh` makes a PC of 50 MHz, as in the release -> `build/ulx3s_50/ulx3s_pc.bit`, with little margin ([how](plan.md#speed)). It routes all its seeds to the end, four at once with
2.5 GB of memory each. Of the first four, 2 and 4 are good enough; `SEEDS=4` makes only the best. `PC_HZ=50000000 sim/ulx3s.sh build` makes the simulated board like that.
The 45 MHz of v0.5 can be built from its tag.

If only the BIOS has changed, `MHZ=50 FAST=1 synth/build.sh bios` puts it into the design that is already placed and routed -> `build/ulx3s_50/ulx3s_pc_bios.bit`. That takes seconds,
and the circuit and its timing stay as they are. Changes to the hardware or to the boot settings need the whole build.

## Make an SD card

From `FD13LITE.img` of [FreeDOS 1.3 LiteUSB](https://www.freedos.org/download/), FreeDOS game packages and the DOS extenders that 32-bit
programs need. `tools/make_card.py --help` says where to get them. For the command `mouse`, add `ctmouse.zip`.

```bash
dos/build.sh
tools/make_card.py FD13LITE.img card.img game.zip dos32a.zip csdpmi7b.zip emu387.dxe
sudo tools/write_card.sh card.img /dev/sdX              # ERASES the card, after a backup of its first 520 MB
```

`tools/release.sh FD13LITE.img BITSTREAM.bit firmware/ble/build` makes the files of a release, with free software only; the last argument is the ESP32-C6 firmware's build folder.

## CoreMark on FreeDOS

The release card has the required DPMI server, `CWSDPMI.EXE`. With the board at the DOS prompt, run these commands on the host.

```bash
dos/coremark/build.sh
tools/send.py build/coremark/bench/COREMARK 'C:\BENCH'
tools/send.py --quit build/coremark/COREMARK.BAT 'C:\BAT'
```

The build downloads [CoreMark 1.01](https://github.com/eembc/coremark/tree/v1.01). It uses `i586-pc-msdosdjgpp-gcc` from the PATH
or fetches DJGPP GCC 12.2.0 into `.tools` on x86-64 Linux. Both downloads are checked against pinned SHA-256 sums.
To make a new card, add `BENCH=build/coremark/bench` and the CWSDPMI package to the `make_card.py` command above.
To replace an installed build, pass `--force` to both upload commands.

Type `coremark` in DOS for an automatically timed run. For three performance runs and a validation run, type
`C:\BENCH\COREMARK\CHECK.BAT`. This replaces the four logs in that folder. After DOS returns to the prompt, fetch the logs on the host.

```bash
mkdir -p build/coremark/results
tools/send.py --get --quit 'C:\BENCH\COREMARK\'{PERF1,PERF2,PERF3,VALID}.LOG build/coremark/results
```

Use the median of the three performance rates. All four logs must say `Correct operation validated` and show at least 10 seconds.
The workload is integer only. DJGPP's `uclock()` reads the PC interval timer. The executable includes x87 emulation for time
conversion and printing outside the timed loop, so no separate `EMU387.DXE` is needed.

### Compare with RISC-V Linux

Set `RVCC` to a RISC-V Linux cross compiler to build `build/coremark/coremark-rv` alongside the DOS program. For example,
with a `linfpga` Buildroot tree next to this repository, use
`RVCC=../linfpga/build/linux/host/bin/riscv32-linux-gcc dos/coremark/build.sh`. Arguments to the build script replace the
optimization flags on both targets. Use `dos/coremark/build.sh -Os` for the size optimization used by Buildroot.

Copy `coremark-rv` to the Linux target and run the same single-context, 2,000-byte test as in `CHECK.BAT` in a fresh directory.

```sh
for i in 1 2 3; do ./coremark-rv 0 0 0x66 1100 > "PERF$i.LOG"; done
./coremark-rv 0x3415 0x3415 0x66 1100 > VALID.LOG
```

At 1,100 iterations, expect `crcfinal` of `0x33ff` for performance and `0x30f5` for validation. If either target finishes in
under ten seconds, increase the iteration count on both. The final CRC depends on that count. Copy the Linux logs back to
`build/coremark/riscv` and run `dos/coremark/compare.py build/coremark/results build/coremark/riscv` on the host.

### Measurements at 50 MHz

Median iterations per second from three runs of 1,100 iterations on the same ULX3S. The RISC-V machine was the two-core
`linfpga` build with eight TLB entries. CoreMark used one context on each machine. All performance and validation runs
lasted at least ten seconds and passed with matching CRCs.

| Optimization | la486 v0.6, FreeDOS | VexRiscv RV32IMAC, Linux |
|---|---:|---:|
| `-Os` | 75.85 | 61.13 |
| `-O3 -fomit-frame-pointer -funroll-loops` (default) | 102.61 | 95.83 |

The default flags gave a 35% gain on la486 and 57% on VexRiscv over `-Os`. The 7% lead for la486 with these flags includes
the effects of different compilers, operating systems and memory systems. la486 used 100 MHz SDRAM and VexRiscv 125 MHz.
In single trials of 1,400 iterations on la486, plain `-O2` gave 91.75 iterations/s and plain `-O3` gave 90.50.

```text
CoreMark 1.0 : 102.605816 / GCC12.2.0 -O3 -fomit-frame-pointer -funroll-loops -march=i486 -s -lemu / Heap in RAM
CoreMark 1.0 : 95.827163 / GCC15.3.0 -O3 -fomit-frame-pointer -funroll-loops -s -lrt / Heap in RAM
```

## 2D graphics for games

[GFXBENCH](../dos/gfxbench/README.md) times what 2D games do, from sprites to whole scenes, in 320x240 and in both SVGA modes, and gives one weighted score.
100 is v0.6 at 50 MHz.

## Test the board

| Command | What it does |
|---|---|
| `synth/video_test.sh` | a small bitstream with test pictures and tones |
| `tools/video_test.py --edid` | shows what the monitor supports; `--mode 0` to `5` chooses a mode |
| `synth/usb_test.sh` | a small bitstream with the USB host and a recorder |
| `tools/usb_test.py --for 60` | prints every packet and every change of the USB wires |
| `tools/console.py` | the terminal as the PC's keyboard, with the PC's debug output; Ctrl-] ends |
| `tools/usblog.py` | prints what `USBLOG.COM` reports about the keyboard port while DOS runs |

| LED | Meaning | Button or switch | Meaning |
|---|---|---|---|
| D0 | blinks: the PC's clock | FIRE1 | reset |
| D1 | the SDRAM is ready | FIRE2 | while held: every I/O access on the serial port |
| D2 | the CPU is at work | UP | the CPU's registers on the serial port |
| D3 | text mode | DOWN | while held: a tone of 1 kHz |
| D4 | 28 MHz pixels, otherwise 25 | switch 1 | off: 60 Hz; on: the VGA's own rates |
| D5 | a byte came from the computer | switch 2 | off: DVI without sound; on: HDMI |
| D6 | the PC is held in reset | | |
| D7 | a PLL is not locked | | |

## Files over the serial cable

`tools/send.py` copies files and folders to the PC and reads each one back to compare it. `RECV.COM` receives them; `tools/make_card.py` puts
it on the card. On a card without it, `tools/send.py --install` types a small loader into DOS that fetches it. With the fast port (`patches/0010`, I/O ports 208h and 209h) the line runs at 3 Mbit/s:
1.8 MB took 12 seconds on the board, reading back included.
Without it the bytes go the keyboard's way, at 0.8 KB a second.

`tools/send.py --get 'C:\GAMES\DOOM\DOOM00.PCX' .` fetches files from the PC. A card made before that command existed needs the new `RECV.COM`
first: `tools/send.py --install --quit`.

Every run of `tools/send.py` also sets the PC's date and time from this computer; `tools/send.py --time --quit` does only that.

## Screenshots over the serial cable

`tools/shot.py picture.png` takes one while a DOS program runs. `SHOT.COM` has to be in the PC's memory; the card's startup file loads it, and it
needs 1 KB. It stops the program, answers questions for the VGA's or SVGA's registers and memory (`dos/shotcore.inc`), and the picture is drawn on this
computer. It does not work in Setup, before DOS has started, or in a program that keeps the timer interrupt from DOS. For Doom there is
another way: started with `-devparm` it writes a screenshot to its folder when F1 is pressed.

`sim/shot.sh` compares such pictures with what the model monitor gets, pixel by pixel, in 14 modes.

## Repeat the measurements

```bash
scripts/fetch_upstream.sh
experiments/ecp5_fit/synth.sh core3_nofpu       # -> tmp/fit/core3_nofpu/stat.txt
experiments/ecp5_fit/pnr.sh core3_nofpu 1 60    # seed 1, asking for 60 MHz
python3 experiments/ecp5_fit/critpath.py tmp/fit/core3_nofpu/r1.json
```

`soc_la486` is the whole lean PC and `core3_la486` its CPU. The other names are early estimates with an empty x87, not working designs.
