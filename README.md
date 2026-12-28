# la486

A 486-class DOS PC for the [ULX3S](https://github.com/emard/ulx3s) board (Lattice ECP5-85F), built with open tools. It is a port of
[open486](https://github.com/open486/open486_fpga), which targets a Xilinx Artix-7.

| ![BIOS](docs/images/bios.png) | ![FreeDOS](docs/images/freedos.png) | ![Doom](docs/images/doom.png) |
| :---: | :---: | :---: |
| BIOS | FreeDOS | Doom |

*Doom: taken on the board, with its own screenshot key. The other two are from the Verilator simulation of the PC.*

## The PC

| Part | |
|---|---|
| CPU | 486SX class, 37.5 MHz, no x87 |
| Memory | 30 MB of RAM, 64 KB of L2 cache |
| Video | VGA over HDMI, at 60 Hz or with the original timing; no SVGA modes |
| Sound | Sound Blaster 16, OPL3 and PC speaker, over HDMI and on the headphone jack |
| Disk | microSD card |
| Input | USB keyboard, or typing over the serial cable |

It boots FreeDOS from the card and runs real-mode games and Turbo Pascal.

**Known limits:** a USB keyboard sometimes drops out until it is replugged. A real mouse does not work yet, but the keyboard can
play one (below). Programs that need SVGA modes or an
x87, such as Quake, do not run. Open Cubic Player hangs in its x87 mixer: remove `devwMixF` from `wavetabledevices` in `CP.INI`.

Programs that ask for expanded memory (EMS) need Jemm from FreeDOS, and Jemm has to be told where its page frame goes:
`JEMM386 LOAD I=D000-DFFF`. Without that it only warns, and the program then loads its data over the BIOS's. Second Reality by Future Crew
plays from start to end this way, with "SoundBlaster (mono)".

## Quick start

**Without building:** the [releases](https://github.com/sigman78/la486/releases) have the bitstream and an SD card image with FreeDOS and four
free games, Freedoom among them. For a ULX3S with the 85F and 32 MB of SDRAM:

```bash
openFPGALoader -b ulx3s la486-ulx3s-85f.bit             # until power-off
unzip la486-sdcard.img.zip
sudo tools/write_card.sh la486-sdcard.img /dev/sdX      # ERASES the card (1 GB or more), after a backup of its first 520 MB
```

Then go on with step 3. **To build it yourself** you need yosys with the slang plugin, nextpnr-ecp5, ecppack and openFPGALoader (all in the
[OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)); Python 3 and GNU binutils.

**1. Build and load the bitstream.** Placing and routing takes from 20 minutes to more than an hour.

```bash
synth/build.sh
openFPGALoader -b ulx3s build/ulx3s/ulx3s_pc.bit        # until power-off
```

**2. Make the SD card** from `FD13LITE.img` of [FreeDOS 1.3 LiteUSB](https://www.freedos.org/download/), FreeDOS
game packages and the DOS extenders that 32-bit programs need. `tools/make_card.py --help` says where to get them.

```bash
dos/build.sh
tools/make_card.py FD13LITE.img card.img game.zip dos32a.zip csdpmi7b.zip emu387.dxe
sudo tools/write_card.sh card.img /dev/sdX              # ERASES the card, after a backup of its first 520 MB
```

**3. Connect** the monitor to HDMI, the computer to US1, and a keyboard to US2 through an OTG adapter. Set switch 1 off for a monitor that
refuses 70 Hz, and switch 2 on for sound over HDMI. FIRE1 is reset.

**4. Copy more files** over the USB cable, while DOS is at its prompt:

```bash
tools/send.py mygame/ 'C:\GAMES'
```

`tools/console.py` turns the terminal into the PC's keyboard, and `tools/shot.py picture.png` takes a picture of the PC's screen.

## Start without a computer

```bash
openFPGALoader -b ulx3s --dump-flash --file-size 16777216 flash-before.bin    # keep what is in the flash now
openFPGALoader -b ulx3s -f build/ulx3s/ulx3s_pc.bit                           # into the flash
```

From then on the PC starts by itself when the board gets power. To go back, write `flash-before.bin` the same way.

What is changed in Setup (Del at the start) is kept in the flash as well, in two blocks near its end: F90000h and FD0000h. The date and time
come from the board's clock chip. It needs a CR1225 battery in the board's holder to go on without power. DOS's `date` and `time`
set it, and so does every run of `tools/send.py`.

## The keyboard as a mouse

Type `mouse` before starting a program that needs one. It loads `KEYMOUSE` and FreeDOS's mouse driver, CTMOUSE; `ctmouse.zip` has to be among
the packages given to `make_card.py`. Scroll Lock then switches between keyboard and mouse. For keyboards without that key,
`mouse F12` or `mouse F11` adds another one. `mouse 6` starts with speed 6 of 7; without a number it is 4.

| Keys | While the mouse is on |
|---|---|
| Arrows, keypad | move, faster the longer they are held; slowly with Shift |
| Space, Z, keypad 5 | left button |
| X, keypad + | right button |
| C, keypad - | middle button |
| [ and ] | slower and faster |

All other keys keep working. Protected-mode games such as Doom take the keyboard for themselves, and there it has no effect.

## Documentation

- [docs/plan.md](docs/plan.md): status, design decisions with measurements, next steps
- [docs/development.md](docs/development.md): source layout, simulation, tests, board diagnostics

## License

[MIT](LICENSE), with two exceptions: `patches/` changes open486 and is under its Apache License 2.0, and `rtl/pccfpga/` comes from
[pccfpga](https://github.com/sigman78/pccfpga) under [its own MIT license](rtl/pccfpga/LICENSE). open486 itself is not in this repository;
the build fetches it.
