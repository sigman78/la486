# la486

A 486-class DOS PC for the [ULX3S](https://github.com/emard/ulx3s) board (Lattice ECP5-85F), built with open tools. It is a port of
[open486](https://github.com/open486/open486_fpga), which targets a Xilinx Artix-7.

| ![BIOS](docs/images/bios.png) | ![FreeDOS](docs/images/freedos.png) | ![Doom](docs/images/doom.png) |
| :---: | :---: | :---: |
| BIOS | FreeDOS | Doom |

## The PC

| Part | |
|---|---|
| CPU | 486SX class, 50 MHz, no x87 |
| Memory | 30 MB of RAM, 64 KB of L2 cache |
| Video | VGA over HDMI, at 60 Hz or with the original timing; SVGA at 640x480 with 256 or 65,536 colours |
| Sound | Sound Blaster 16, OPL3 and PC speaker, over HDMI and on the headphone jack |
| Disk | microSD card |
| Input | USB keyboard, which can play the mouse as well; Bluetooth keyboard, mouse and gamepad with an ESP32-C6 added; or typing over the serial cable |
| Comforts | starts by itself from the board's flash, keeps its settings, date and time; files and screenshots over the USB cable |

It boots FreeDOS from the card and runs DOS games, protected-mode ones such as Doom included, demos such as Second Reality, and Turbo Pascal.

**Known limit:** there is no x87 FPU, so programs that need one, such as Quake, do not run.

## Quick start

You need a ULX3S with the 85F and 32 MB of SDRAM, a microSD card of 1 GB or more, an HDMI monitor, a USB keyboard with an OTG adapter, and
[openFPGALoader](https://github.com/trabucayre/openFPGALoader).

**1.** Clone this repository. Get the bitstream and the SD card image from the [latest release](https://github.com/sigman78/la486/releases/latest).
The image has FreeDOS and four free games, Freedoom among them.

**2.** Write the card and put it into the board:

```bash
unzip la486-sdcard.img.zip
sudo tools/write_card.sh la486-sdcard.img /dev/sdX      # ERASES the card, after a backup of its first 520 MB
```

**3.** Connect the monitor to HDMI, the computer to US1 and the keyboard to US2. Set switch 1 off for a monitor that
refuses 70 Hz, and switch 2 on for sound over HDMI.

**4.** Load the bitstream. It stays until power-off; the [guide](docs/guide.md#start-without-a-computer) says how to keep it on the board.

```bash
openFPGALoader -b ulx3s la486-ulx3s-85f.bit
```

At the prompt, type `freedoom`, `kilo`, `bird` or `tetris`.

## Bluetooth

An ESP32-C6 plugged into the header J2 adds a Bluetooth LE keyboard, mouse and gamepad. DOS and its games see a PS/2 keyboard, a PS/2 mouse and a joystick, so they need nothing
extra; for games without a joystick the gamepad can be keys. `ble` in DOS opens a menu to pair devices. The
[guide](docs/guide.md#bluetooth-keyboard-mouse-and-gamepad) says how to set it up; the C6's firmware is in the release.

## Build

To build the bitstream yourself, see [docs/development.md](docs/development.md#build). The plain build makes a PC of 37.5 MHz; the release's 50 MHz need the optional faster tools.

## Write DOS games

[The optional C and C++ tools](dos/gamedev/README.md) let you use DJGPP and Allegro on the board with the RHIDE text IDE,
or build on Linux and run on the board over USB.

## Benchmarks

Measured on the board. The nearest PC that TOPBENCH knows for 232 points is a 486DX2-66 with 218.

| Benchmark | v0.4, 37.5 MHz | v0.5, 45 MHz | v0.6, 50 MHz |
|---|---|---|---|
| TOPBENCH | 175 | not measured | 232 |
| 3DBench 1.0c | 35.1 fps | 41.7 fps | 46.0 fps |
| PC Player Benchmark, 320x200 | 7.5 fps | 8.9 fps | 9.7 fps |
| Doom, `-timedemo demo3`, full detail, with sound | 19.6 fps | not measured | 25.6 fps |
| [CoreMark 1.0](docs/development.md#coremark-on-freedos), one context | not measured | not measured | 102.61 iterations/s |

## Documentation

- [docs/guide.md](docs/guide.md): copy files, take screenshots, start without a computer, Setup and clock, the keyboard as a mouse, Bluetooth, EMS
- [docs/plan.md](docs/plan.md): status, design decisions with measurements, next steps
- [docs/bluetooth.md](docs/bluetooth.md): Bluetooth keyboards, mice and gamepads through an ESP32-C6: wiring, pairing, how it works
- [docs/development.md](docs/development.md): build from source, make an SD card, source layout, simulation, tests, board diagnostics

## License

[MIT](LICENSE), with two exceptions: `patches/` changes open486 and is under its Apache License 2.0, and `rtl/pccfpga/` comes from
[pccfpga](https://github.com/sigman78/pccfpga) under [its own MIT license](rtl/pccfpga/LICENSE). open486 itself is not in this repository;
the build fetches it.
