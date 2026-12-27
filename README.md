# la486

A 486-class DOS PC on the [ULX3S](https://github.com/emard/ulx3s) (Lattice ECP5-85F, 32 MB SDRAM), as a port of an
existing FPGA 486. Wanted: picture and sound, keyboard, a mouse if it is cheap, and DOS games.

**State:** the PC runs on the board at 37.5 MHz, starts FreeDOS from the SD card and plays a real-mode game (Kiloblaster) with a USB
keyboard. No sound yet, no mouse.
[docs/feasibility.md](docs/feasibility.md) has the answer to "does it fit, how fast, from which project, and in what order".

## Layout

| Path | What |
|---|---|
| `docs/feasibility.md` | requirements, the two candidates, measured size and speed on the ECP5, risks, plan |
| `experiments/ecp5_fit/` | the scripts behind the measurements |
| `patches/` | our changes to open486, one patch a subject |
| `rtl/top/` | the board's top level: clocks, resets, the PC, memory, picture |
| `rtl/test/`, `tools/video_test.py` | the picture alone: test patterns, clock counters, the monitor's abilities |
| `rtl/test/usb_test.sv`, `tools/usb_test.py` | US2 alone: writes down all that a USB keyboard and the host say to each other |
| `rtl/mem/line_port.sv` | the SDRAM adapter: open486's cache lines on one side, `sdram_ctrl` on the other |
| `rtl/pccfpga/` | the SDRAM controller, DVI output, PLLs and helpers from `../pccfpga` (MIT); each file's first line says what was changed |
| `rtl/cpu/c3_nofpu.v` | the empty module that stands where the x87 was |
| `synth/` | the bitstream: build script, pin file, check of the memories' contents |
| `sim/` | the whole PC and the whole board in Verilator, the SDRAM model, our tests |
| `tools/console.py` | type on the PC from this computer, over the USB serial port |
| `tools/make_card.py`, `write_card.sh` | the content of an SD card, FreeDOS and games; and putting it on the card, with a backup of what was there |
| `scripts/fetch_upstream.sh` | clones the upstream projects at the versions that were measured |
| `scripts/ecp5.sh` | makes upstream's sources ready for yosys and the ECP5 |
| `scripts/lean.sh` | empties the blocks that do not fit the chip, for synthesis and simulation alike |
| `scripts/open486.sh` | makes `build/open486`, upstream plus our patches; `save` writes commits made there back to `patches/` |
| `third_party/`, `build/`, `tmp/` | upstream clones, build results and scratch files, not in git |

## Simulate the PC

The PC as it will be built for the board: without the blocks that do not fit (`scripts/lean.sh`; `FULL=1` before `build.sh` and `run.sh`
keeps them), no x87, 30 MB of RAM and the video memory in one 32 MB SDRAM, 64 KB L2, 40 MHz. Needs Verilator,
Python 3 (with Pillow for the screenshots) and GNU `as` / `ld`.

```bash
sim/unit.sh             # the SDRAM adapter alone, random traffic
sim/usb.sh              # the USB host against model keyboards and mice, 16 cases (20 seconds)
sim/usb_test.sh         # the USB recorder with a model keyboard
sim/build.sh            # the PC -> build/sim/obj/Vtb_sysbios
sim/run.sh nofpu        # how the CPU behaves without x87
sim/run.sh memmap       # the memory map
sim/run.sh disktest     # open486's BIOS disk test
sim/freedos.sh FD13LITE.img     # FreeDOS 1.3 to its prompt, with two typed commands (12 minutes)
sim/run.sh DISK.img 65,16,63 +capture_at=200000000     # boot a disk image, screenshot after 200 M clocks
```

A run leaves its console text, log and screenshots in `build/sim/run_NAME/`. One second of PC time takes about 3 minutes.

## Simulate the board

The same sources as the bitstream, from the 25 MHz oscillator to the pins: the PLLs, clock switches and DDR outputs are models, the
SDRAM chip sits on its pins, and a monitor decodes the picture from the four HDMI wires and compares it with what the PC sent.

```bash
sim/ulx3s.sh build
sim/ulx3s.sh screen +ms=140 +see_from=74                 # the BIOS screen -> build/ulx3s/sim/run_screen/at_140.png (1 minute)
tools/console.py --type '<Del>' --keys-file keys.txt     # keys for the serial port; the first number is the wait in ms: make it 104
sim/ulx3s.sh setup +ms=215 +see_from=155 +keys=keys.txt  # BIOS Setup (2 minutes)
sim/ulx3s.sh reset +ms=55 +see_from=18 +reset_at=28      # the reset button
printf '104 29\n20 f0\n1 29\n' > space.txt                 # the space bar, so that the BIOS does not wait
sim/ulx3s.sh card +ms=520 +see_from=500 +keys=space.txt +sd_bin=build/sim/run_disktest/disk.img +want=PASS   # the disk test, from a card (6 minutes)
printf '175 00 4c\n' > del.txt                           # Del on a USB keyboard: ms to wait, modifiers, HID key
sim/ulx3s.sh usb +ms=260 +see_from=225 +usb_keys=del.txt # opens Setup
```

## On the board

```bash
synth/build.sh                  # yosys (4 minutes), nextpnr with four seeds (20 minutes or more, 2 GB each) -> build/ulx3s/ulx3s_pc.bit
fpga-lease run --for 5m --what "la486" -- openFPGALoader -b ulx3s build/ulx3s/ulx3s_pc.bit       # until power-off
tools/console.py                # this terminal is the keyboard now; Ctrl-] ends
```

The monitor goes on the HDMI connector, the USB cable on US1. A USB keyboard goes on US2, the other micro-USB
connector, through an OTG adapter; the serial port is a second keyboard, 115200 baud, and the PC's debug output comes back on it.
The board's flash is not connected to the PC: settings last until power-off.

**If a USB keyboard does nothing:** `synth/usb_test.sh` builds a small bitstream with the same USB host and a recorder (half a minute). Load
it and run `tools/usb_test.py --for 60`: it prints every packet, every change of the wires, and how fast the wires discharge. A keyboard
that also does Bluetooth has to be switched to its cable. Hubs are not supported.

**The disk** is the SD card, from its first sector. `tools/make_card.py` makes a content with FreeDOS and games:

```bash
tools/make_card.py FD13LITE.img card.img kiloblas.zip wing.zip      # where to get them: make_card.py --help
sudo dd if=card.img of=/dev/sdX bs=4M conv=fsync status=progress   # ERASES the card; sdX is its name in lsblk
```

The ESP32 shares the card's pins, so the bitstream keeps it in reset.

**70 Hz or 60:** a VGA shows text and most games at 70 Hz, and many monitors refuse that over HDMI. With switch 1 off, every mode goes out
at 60 Hz, as 640x480 or 720x480 with black bars; programs that wait for the retrace then run 14 % slower. With switch 1 on, the modes
are a VGA's own. What a monitor takes shows `synth/video_test.sh`, a small bitstream with test pictures (6 seconds to build), with
`tools/video_test.py --edid` and `--mode 0` to `5`.

| LED | | Button | |
|---|---|---|---|
| D0 | blinks: the PC's clock | FIRE1 | reset |
| D1 | the SDRAM is ready | FIRE2 | while held: every I/O access on the serial port |
| D2 | the CPU is at work | UP | the CPU's registers on the serial port |
| D3 | text mode | | |
| D4 | 28 MHz pixels (text), otherwise 25 | | |
| D5 | a byte came from the computer | | |
| D6 | the PC is held in reset | | |
| D7 | a PLL is not locked | | |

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
