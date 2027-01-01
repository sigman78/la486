# Plan

A 486-class DOS PC on the ULX3S (Lattice ECP5-85F, 32 MB SDRAM): picture, sound, keyboard, mouse, and DOS games.

Numbers are measured with yosys 0.72 and nextpnr 0.11 at speed grade 6 unless they are marked *estimate*.

## Status

| Step | Done when | State |
|---|---|---|
| 1. The PC in simulation, as it will be built | the disk test passes and FreeDOS boots | done, 26 December 2026 |
| 2. First light | the BIOS screen is on the monitor | done, 26 December 2026 |
| 3. DOS from the SD card, USB keyboard | a real-mode game plays | done, 27 December 2026 |
| 4. Sound over HDMI and on the jack | a protected-mode game plays with music | done, 27 December 2026: Doom |
| 5. Mouse and gamepad | they work in DOS programs | done, 30 December 2026: over Bluetooth, in Volkov Commander and Golden Axe |
| 6. Speed | 50 MHz | reached: v0.6 runs at 50 MHz |
| 7. SVGA at 640x480 | a program that asks for VESA mode 101h shows its picture | done, 28 December 2026: Wing |
| 8. Extras: floppy images, network | | open |

### Next

1. **Keyboard drop-outs.** A USB keyboard on US2 sometimes disappears from the bus and is found again after replugging. The cause is
   not known. The host reports "nothing attached" and hardly any transmission errors, so the suspects are the contact, the 5 V on US2 and
   the keyboard's own firmware. The wires' levels and a count of the losses can be read at ports 204h-207h, and `dos/usblog.S` logs them.
   One keyboard with a battery, for Bluetooth and USB, drops out far more often than QMK ones do, up to 13 times in 6 minutes (replugging included), and then
   leaves both wires low: it takes its own pull-up away. US2 gets its 5 V through a diode (D8), about 0.35 V less than US1, which may be too little for it.
2. **The keyboard as a mouse:** `KEYMOUSE.COM` (`dos/keymouse.S`) feeds a mouse driver from the arrow keys. It needs no change to the FPGA. Passes in
   simulation, also with FreeDOS and CTMOUSE; BlockDrop plays with it on the board, speed keys included (27 December 2026). For protected-mode programs with a
   keyboard interrupt of their own it reads each key a second time from port 60h. That works with Wing on the board (28 December 2026).
3. **Comforts** (on the board since 28 December 2026): the PC starts from the flash by itself, the clock chip on the board keeps the time (`patches/0015`,
   `sim/hwclock.sh`), Setup's changes stay in the flash (`patches/0014`, `0016`), and `tools/shot.py` takes screenshots over the cable (`patches/0017`,
   `sim/shot.sh`). Still to check is the clock with the board unplugged: the battery in the test board seems to be empty.
   The flash logic took a set quad-enable bit, usual on the ULX3S's chips, for a failed write; and the BIOS never looked for saved settings, because
   the bitstream's own settings block looked like a running PC's.
4. **Bluetooth:** keyboard, mouse and gamepad work through an ESP32-C6 on the header J2, with `BLE.COM` to pair and list devices, see [bluetooth.md](bluetooth.md). Still to do is
   pairing over the board's own serial cable.
5. **Prehistorik 2:** the line of text that scrolls sideways in its intro jiggles back and forth on the board. The cause is not known. The game moves it
   with the VGA's pixel panning, once per frame, and every eight pixels by one character in the text memory.
6. **Network over WiFi** (an idea, nothing built): the ESP32-C6, beside Bluetooth, does all of it. DOS only gets a small driver.
   - *In DOS* a resident packet driver, a program of our own with the usual interface at a software interrupt. mTCP and other programs with a stack of their
     own then work as they are; they believe in an Ethernet card. No NE2000 in the FPGA (about 700 LUTs and 8 block RAMs saved).
   - *In between* the line of `BLE_PORT`, with frames beside the reports. It has 1 Mbit/s, about 100 KB/s; faster is possible. Long frames go in short
     pieces, so that mouse and gamepad do not wait. Its text channel has only 7 bits, so the frames need a kind of report of their own.
   - *In the C6* a small network of its own with DOS as the only other member: it gives DOS its address (DHCP), answers for names (DNS), and passes on
     what goes outside under its own WiFi address (NAT). Not tried: NAT from such a line to WiFi, and WiFi and Bluetooth at once under load.
   - *HTTPS* ends in the C6: DOS asks for a page by plain HTTP, the C6 fetches it with TLS (mbedTLS and the root certificates of ESP-IDF). As it answers for the
     names, it knows which server is meant. A wrong certificate has to be an error page, never a silent pass.
   - *Later, perhaps:* TCP itself in the C6, for programs of our own (open, read, write, close), as FujiNet does for 8-bit computers. Less work for the CPU,
     but no existing DOS program knows it.
   - *TLS in DOS itself* is possible (curl, Links), and mostly multiplies long numbers. This CPU does 32 x 32 bits in about 6 clocks, a real 486 in 13 to 42, so
     good code could get below a second for a connection (*estimate*).
   - *First step:* WiFi and Bluetooth in one firmware, without the FPGA, and how mouse and gamepad feel under load.

## Decisions

### Start from open486

| | [open486](https://github.com/open486/open486_fpga) | [z486](https://github.com/nand2mario/z486) with [z486_MiSTer](https://github.com/nand2mario/z486_MiSTer) |
|---|---|---|
| Upstream target | Artix-7 100T, 100 MHz | Cyclone V, 90 MHz |
| CPU without x87 on the ECP5 | 47.4k cells, 42 to 45 MHz | 38.7k cells, 33 to 34 MHz |
| Video memory | external RAM, about 10 block RAMs of buffers | 128 of the chip's 208 block RAMs |
| Disk, keyboard, ROM loading | in the FPGA | by MiSTer's ARM processor |
| BIOS | its own, built from source | images derived from Bochs |
| License | Apache 2.0, small BSD parts | CPU Apache 2.0; the PC repository names none |

open486 clocks about 30 % higher on this chip, leaves the block RAM free and needs no ARM. It is larger by 9k cells. z486's CPU inside
open486's PC remains the fallback if logic runs out.

### Leave out the x87 and what games do not need

| Build | Cells of 83,640 | Block RAMs of 208 | Result |
|---|---|---|---|
| CPU without x87 | 47,403 (57 %) | 47 | 42 to 45 MHz |
| CPU with x87 | 65,665 (79 %) | 58 | 39 MHz |
| Whole PC with x87 | 100,998 (121 %) | 177 | does not fit |
| Whole PC without x87 | 83,014 (99 %) | 131 | does not route |
| Also without 2D accelerator, SVGA modes, CD menu, network and second USB port | 74,063 (89 %) | 118 | 40.7 to 44.9 MHz |
| v0.2: with all board parts, sound and the fast serial port | 76,565 (91 %) | 164 | 44.8 MHz, runs on the board at 37.5 MHz |
| v0.4: SVGA at 640x480 as well | 78,830 (94 %) | 169 | 41.1 MHz with `FAST=1 GOAL=40`, runs on the board at 37.5 MHz |
| v0.5 | 79,329 (94 %) | 170 | 46.3 MHz, runs on the board at 45 MHz |
| v0.6, the current design | 76,491 (91 %) | 170 | 51.8 MHz with `MHZ=50 FAST=1`, runs on the board at 50 MHz |

The x87 costs 18k cells. Programs that need it, such as Quake, do not run. `patches/0001` makes the PC an honest 486SX: x87 instructions do
nothing, probes find no x87, and with `CR0.EM` set they fault for an emulator.

SVGA is there at 640x480 only (`patches/0018`), with 256 or 65,536 colours, through the window at A0000h or the linear frame buffer. `patches/0028`
gives programs in protected mode their own functions for bank, start and palette (4F0Ah), which Allegro wants before it uses the linear one. All this needs only the 25 MHz
pixel clock that is there already; 800x600 needs 40 MHz, and all four PLLs are in use. The BIOS offers just these modes. v0.2 had no SVGA picture, though its BIOS
offered the modes; `NOVESA.COM` (`dos/novesa.S`) hides them there and does nothing on later versions, so one card serves both.

### One SDRAM for everything

30 MB belong to the PC, 1.75 MB to the frame buffer and 256 KB to the VGA. `rtl/mem/line_port.sv` turns the cache's 128-bit lines into
SDRAM bursts and crosses from the PC's clock to 100 MHz. A lone read of a line takes 0.34 µs on average in simulation.

### HDMI at 60 Hz

A VGA shows text and most games at 70 Hz, which many monitors refuse over HDMI. `patches/0008` makes every mode 60 Hz, with the picture
centered in 480 lines. A switch on the board brings the original timing back.

### A USB host for full speed

open486's USB host knew only low-speed devices. Most keyboards are full speed and cannot change that, so `patches/0009` adds it.
Hubs are not supported.

### The ESP32 stays in reset, for now

It shares pins with the SD card. Bluetooth goes through an [external ESP32-C6](bluetooth.md) instead, which needs none of them. Left for the ESP32 are the date
from the network and disk images over WiFi:

- The firmware must leave GPIO 2, 4 and 12 to 15 alone: they are the SD card's. GPIO12 (`sd_d[2]`) has to be low when the ESP32 leaves its
  reset, unless its efuse fixes the flash voltage. The FPGA can hold it low for that moment, so no efuse needs to be burnt (not tried yet).

## Speed

| | open486 at 100 MHz | Here at 40 MHz, *estimate* | Measured on the board, 37.5 MHz | 50 MHz |
|---|---|---|---|---|
| TOPBENCH | 471 | 190; upstream puts a fast 486DX2-66 at 173 | 175 | 232 |
| 3DBench 1.0c | 95.6 | 38 | 35.1 | 46.0 |
| Doom, full detail | 50.4 fps | 20 fps | 19.6 fps | 25.6 fps |

The left column is upstream's own; the estimate is scaled with the clock. Doom is the shareware version's
`doom -timedemo demo3` with sound and the status bar, 2134 frames in 3815 ticks of 1/35 s (2916 at 50 MHz).
PC Player Benchmark (`pcpbench /vgamode /once`) gives 7.5 fps. SpeedSys 4.78 hangs at "Memory type", and the game EWSNAKE hangs after its start, at 50 MHz as before; neither has been looked into. 3DBench 1.0 stops with "Packed file is
corrupt", as such packed programs do in the lowest 64 KB of memory; with `loadfix` before its name the message is gone.

At 45 MHz (v0.5): 41.7 fps in 3DBench 1.0c and 8.9 fps in the PC Player Benchmark, 19 % more. At 50 MHz (v0.6, `MHZ=50 FAST=1 synth/build.sh`): 46.0 and 9.7 fps.
What made it possible, by the CPU's clock after routing:

| Step | CPU | Memory, needs 100 MHz |
|---|---|---|
| v0.4, four seeds | 37 to 41 MHz | 103 to 120 MHz |
| Timing counts three times as much in the placer, and the CPU's 47 cache and microcode RAMs are in one row (`synth/floor.py`) | 45 to 47 | 86 to 106 |
| `patches/0022` and `0023`, and the block RAM's delay for yosys (`synth/ram_delay.py`) | 43 to 47 | 98 to 115 |
| The same, built for 45 MHz, twelve seeds: three are good enough, the best is v0.5 | 46.3 | 103.7 |
| The choice of the next command in `line_port.sv` a clock ahead | 45 to 47 | 114 to 125 |
| Fewer cells, 91 % of the chip: `patches/0024`, `0026`, `0027`, and yosys told to save area where there is time | 48 to 50 | 125 to 136 |
| `patches/0025`, built for 50 MHz, four seeds: two are good enough, the best is v0.6 | 51.8 | 105.9 |

The number of cells was the largest single cause: at 95 % the wires make long detours, and at 91 % every path gets shorter at once. So `patches/0027` halves the TLB (64 entries, a
486 has 32) and the table of branch targets (128). That costs little: against v0.4
the four programs gain 1 to 3 % less than the clock does, and part of that is the SDRAM, whose clock stays the same. The margin at 50 MHz is small, and it has not had a long trial
on the board yet.

The paths left near 20 ns are those to the load data and to the address unit's registers, by one or two long wires each. The next steps for more speed or more margin:

- use the output registers of the cache RAMs, for one more pipeline step
- make the CPU's memory unit smaller; it takes 19k of the CPU's 46k cells
- hand a cache line over while its last words are still coming from the SDRAM, and keep a row open in each bank

## Risks

| Risk | What to do |
|---|---|
| The chip is 91 % full. There, the usual tools needed from 20 minutes to more than an hour for routing, and some seeds never finished | `FAST=1` ([ecp5-fast-tools](https://github.com/sigman78/ecp5-fast-tools)): about 10 minutes for six seeds; add blocks only when others shrink; last resort is z486's smaller CPU |
| The clock stays below 40 MHz | still a playable 486; see [Speed](#speed) |
| The CPU skips segment limit checks on data, as upstream documents | a few DOS extenders and Windows 95 may misbehave; upstream plans a fix |
| Upstream moves fast | keep the changes few and separate in `patches/`, and merge often |
| Block RAM on the ECP5 leaves a colliding read undefined | the simulation returns rubbish on such reads, and the tests still pass |

## Lessons

- yosys kept only the loop's values of a table that is filled by a loop and then from a file, so the PC had no settings.
  `synth/check_roms.py` now compares the netlist's memories with their files.
- nextpnr's `--placer-heap-timingweight 30` raised the lean PC from 37-39 MHz to 43-44 MHz.
- DJGPP programs such as those made with Allegro need `CWSDPMI.EXE` and, without an x87, `EMU387.DXE`. `tools/make_card.py` puts both on
  the PATH, with DOS/32A in the place of DOS/4GW.
- The CPU has its own list of existing I/O ports (`oob_f` in `cpu_io.v`). A new port has to be added there, or reads never reach the bus.
