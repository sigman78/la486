# A 486 PC on the ULX3S: does it fit?

26 December 2026. Marks: **[M]** measured here with the open tools (yosys 0.72+30, nextpnr 0.11.1-207, speed grade 6),
**[U]** the upstream project's own number, **[E]** my estimate.

## Answer

**Yes: a 486SX-class PC at just under 40 MHz fits the ULX3S, with the chip nearly full.** Start from open486.

- **Size.** Without x87, network, 2D accelerator, SVGA modes, CD menu and the second USB port, the whole PC takes 88.5 % of the logic
  **[M]**; with the board's own parts about 92 % **[E]**. With x87 it needs 121 % and does not fit **[M]**.
- **Speed.** The PC as it is now places at 37 to 39 MHz untuned, a little under the 41 to 45 MHz of the first estimate **[M]**. Doom at full
  detail should then run at 18 to 20 fps **[E]**. Quake and other x87 programs are out.
- **Software.** The PC without x87, with the board's memory, boots FreeDOS to its prompt **[M]**.
  On the board it starts from the SD card and plays a real-mode game, Kiloblaster, with a USB keyboard.
- **Main risks.** Logic is the tight resource, the clock has no margin at 40 MHz, and the monitor has to accept 70 Hz modes.
- **ESP32.** Not needed to boot. Best later use: Bluetooth keyboard and mouse.

## What we need, and what the board has

| Need | ULX3S (85F) | Verdict |
|---|---|---|
| Logic | 83,640 LUT4 | the tight one, see [Fit](#fit) |
| Block RAM | 208 EBR of 18 Kbit = 468 KB with parity, 416 KB of bytes | enough for L1 caches and a 64 KB L2, not for VGA memory too |
| Multipliers | 156 of 18x18 | plenty |
| Main memory | 32 MB SDR SDRAM, 16 bit, 100 MHz = 200 MB/s peak | enough for DOS |
| Picture | HDMI connector, driven as DVI | `dvi_out` + `gpdi_out` from `../pccfpga` |
| Sound | 3.5 mm jack, 4-bit resistor DAC per channel | sigma-delta or multi-bit noise shaping. DVI carries no sound |
| Disk | microSD, 4-bit bus | shared with the ESP32: it must stay off those pins |
| Keyboard, mouse | one USB port (US2) wired to the FPGA | one device through an OTG adapter, see [Keyboard](#keyboard). The second needs GPIO wires or the ESP32 |
| BIOS | SPI flash, size depends on the board version | upstream's offset of 12 MB needs a 16 MB chip, otherwise move it. Clock goes through the ECP5's `USRMCLK` |

## The candidates

| | [open486](https://github.com/open486/open486_fpga) | [z486](https://github.com/nand2mario/z486) + [z486_MiSTer](https://github.com/nand2mario/z486_MiSTer) |
|---|---|---|
| Upstream target | Artix-7 100T, Vivado, 100 MHz **[U]** | Cyclone V (DE10-Nano), Quartus, 90 MHz **[U]** |
| CPU pipeline | 8 stages, at most 12 logic levels by rule | 6 stages |
| x87 can be left out | not in core 3: needs a change (see [Risks](#risks)) | yes, `ENABLE_X87=0` |
| CPU without x87 on ECP5 **[M]** | 47.4k logic cells (57 %), 47 EBR | 38.7k logic cells (46 %), 50 EBR |
| Clock on ECP5, no tuning **[M]** | 42 to 45 MHz, four runs | 33 to 34 MHz, two runs |
| VGA memory | in external RAM; ~10 EBR of buffers | in block RAM: 256 KB = 128 of the 208 EBR |
| Disk, floppy, ROM loading | all in the FPGA, straight from the SD card | done by MiSTer's ARM processor |
| Keyboard, mouse | USB HID host in the FPGA, or scan codes over the serial port | from the ARM |
| BIOS | their own, in the repository, builds with binutils | ao486's Bochs-derived images |
| Licence | Apache 2.0, small BSD parts | CPU Apache 2.0. The PC repository names no licence; parts are BSD, the MiSTer framework is GPL |
| Track record | public since 14 Dec 2026, one board, few outside reports yet | since April 2026, many users, long compatibility list, more bugs found and fixed |

**open486 is the better start.** Its CPU clocks about 30 % higher on this chip, its VGA leaves the block RAM free, and there is no
ARM to replace. The price is size: core 3 needs about 9k cells more than z486. If logic turns out to be the blocker, z486's CPU
inside open486's PC is the fallback, at a lower clock. z486 also has the larger user base, so its bug list is a good source of test
games. I found no published ECP5 port of either project.

## Fit

A "cell" is one ECP5 logic cell (`TRELLIS_COMB`: a LUT4, half a carry pair, or a sixth of a small LUT RAM), counted after packing.
The chip has 83,640. These builds measure size and speed, they are not working designs. Two things are missing from them:

- the board's own parts (DVI encoder, SDRAM controller, DAC): 2 to 3k cells more **[E]**
- the logic for a proper no-x87 mode. The x87 is an empty module here, so a little of the CPU around it may have been optimized away too.
  Written since, see the last two rows: it changes little

| Build **[M]** | Cells | EBR of 208 | Multipliers | Result |
|---|---|---|---|---|
| core 3, no x87 | 47,403 (57 %) | 47 | 4 | places, 42 to 45 MHz |
| core 3 with x87 | 65,665 (79 %) | 58 | 24 | places, 39 MHz |
| whole PC with x87, L2 128 KB, no network | 100,998 (121 %) | 177 | 46 | **does not fit** |
| whole PC, no x87, L2 64 KB, no network | 83,014 (99 %) | 131 | 26 | not routed after 25 minutes, two runs: too full |
| the same without 2D accelerator, SVGA modes, CD menu, second USB port | 74,063 (89 %) | 118 | 16 | places, 40.7 and 44.9 MHz. A third run was still routing after 20 minutes |

| core 3 with our no-x87 mode (`core3_la486`) | 46,924 (56 %) | 47 | 4 | places, 38.1 to 44.0 MHz, eight runs, median 42.9 |
| the lean PC as it is simulated: that CPU, 30 MB, one clock (`soc_la486`) | 73,728 (88 %) | 118 | 16 | places, 37.2, 38.9 and 39.3 MHz. A fourth run had no result after 30 minutes |

So **the x87 has to go**; it costs 18k cells. Without it, logic is still the tight resource and block RAM is not.
Cutting L2 cache frees block RAM only, so 64 KB can stay. 128 KB would fit too (about 32 EBR more **[E]**).

Where the cells of the no-x87 PC go **[M]** (before packing, by the name of the cell, so roughly):

| Block | Cells | Can it go? |
|---|---|---|
| CPU | ~46k | its memory unit alone is 19k (caches' ways, TLB, store queue): the first place to look for savings |
| Disk controller, CD drive, SD card | 7.1k | the CD and floppy half could, with work: it is one state machine |
| VGA | 2.8k | no |
| L2 and memory bridge | 2.9k | the L2 part, at a high price in speed |
| PC chips (DMA, timers, interrupts, keyboard, clock) | 2.9k | no |
| Sound Blaster 16 + OPL3 | ~2.8k | no, games want it |
| 2D accelerator | 2.5k | **yes:** only upstream's Windows 95 driver uses it |
| USB ports and keyboard | 3.0k | half of it, with one port, or all of it if the ESP32 brings the keyboard |
| SVGA scanout | 1.9k | yes, at the price of the VESA modes |
| On-screen menu, CD menu, debug monitor | ~2.5k | yes, bit by bit |

## Speed

The first estimates, with an empty x87, placed at 42 to 45 MHz (core 3) and 41 to 45 MHz (the lean PC). The real no-x87 CPU alone is about
as fast, 42.9 MHz in the middle of eight runs. The whole PC with it is slower than estimated, 37 to 39 MHz, and why is not known: its size
is the same, but more than 80 % of its worst paths is wiring. **Later:** with nextpnr's `--placer-heap-timingweight 30`, found in
`../pccfpga`, the same netlist reaches 42.8, 44.0 and 44.3 MHz with three seeds. The board's first build runs at 37.5 MHz and was placed
at 40.3 to 41.5; without sound output, which the tools leave out while no pin uses it, it is smaller than the PC will be.

In all four estimate runs of core 3 the worst path starts at the output of a level 1 cache RAM, and 59 to 68 % of its time is
wiring. The RAM alone takes 5.6 ns to answer, a quarter of the period: its output register would cut that, for one more pipeline
step. So **36 to 40 MHz is the realistic start, 50 MHz a fair goal for tuning [E]**. Upstream's 100 MHz is out of reach.

What 40 MHz means for games: upstream's 100 MHz results **[U]** scaled down with the clock **[E]**.

| | 100 MHz, Arty **[U]** | 40 MHz **[E]** |
|---|---|---|
| TOPBENCH | 471 | ~190. Upstream puts a fast 486DX2-66 at 173 |
| 3DBench 1.0c | 95.6 | ~38 |
| Doom, full detail | 50.4 fps | ~20 fps |

A smaller L2 pulls these down a little, memory that is relatively faster pushes them up. Quake and other x87 programs do not run.

**Memory latency is about a quarter worse than upstream's.** A 16-byte line is 8 words from this SDRAM. The adapter, `line_port`, takes
0.30 to 0.50 µs for a lone read in simulation, 0.34 µs on average, with the PC at 40 MHz and the SDRAM at 100 MHz **[M]**. Upstream
measured 0.27 µs for a line through the Xilinx controller on DDR3 **[U]**. (The first version of this report expected 0.2 to 0.25 µs.) In
CPU clocks it is still the better ratio: 14 at 40 MHz against 27 at 100 MHz. Two things could shorten it: hand over the line while its
last words are still coming, and keep a row open in each bank. Bandwidth is lower too, but the display needs only 36 MB/s in mode 13h
**[U]** of the 200.

## What boots today

Upstream's whole PC, unchanged (x87, 128 MB, 128 KB of L2, DDR3 model), runs in Verilator on this machine **[M]**:

- its BIOS and VGA BIOS build from source with the tools already here
- its BIOS disk test (`INT 13h / 15h / 16h / 1Ah`) ends with PASS
- FreeDOS 1.3 boots from an emulated SD card: kernel, HimemX, then the FreeCom shell working through its startup file after 160 million
  clocks. The run ended there, before a prompt. It took 17 minutes for 3 seconds of PC time

This shows the starting point is sound.

**Step 1 of the plan is done:** the lean PC without x87, with 30 MB and the video memory in one 32 MB SDRAM, a 64 KB L2 and `sdram_ctrl`
behind our adapter, at 40 MHz, in Verilator **[M]**:

- upstream's BIOS disk test ends with PASS
- FreeDOS 1.3 boots to its prompt and runs `ver` and `mem`, typed over the serial keyboard; `mem` shows 30,720 KB (`sim/freedos.sh`)
- our own tests pass: x87 detection, instruction lengths and faults (`sim/tests/nofpu.S`), the memory map (`sim/tests/memmap.S`), random
  traffic through the SDRAM adapter (`sim/unit.sh`)
- the SDRAM model, which checks the chip's timing rules, reported no error in any run

Not covered by it: block RAM that behaves differently on the ECP5 when one address is read and written at once (see the port list below),
the board's pins and clocks, and any game.

## What the port consists of

1. **Board top** (`rtl/top/`, replaces `arty_pc_top.v`; **written, and simulated from the oscillator to the pins**): three of the four
   PLLs. One makes the SDRAM's 100 MHz and 25.0 / 125 MHz for the picture (0.7 % under the VGA standard), one 28.33 / 141.7 MHz for
   text, one the PC's clock: 35.0, 35.7, 36.4, 37.5, 38.5 or 40 MHz. The two clock switches of the chip choose the pixel clock. The
   BIOS sits in block RAM and the flash has no pins, so that the BIOS cannot write into it.
2. **SDRAM adapter** (`rtl/mem/line_port.sv`, **done**, ~1,000 cells, 108 to 128 MHz where it needs 100): upstream's cache asks for whole 128-bit lines with byte masks through one port
   (`ddr3_lite_app.v` is the example to follow). `sdram_ctrl` from `../pccfpga` already has byte masks and streams a row.
   The cache's memory side reached 78 MHz when asked for 45 **[M]**, so it needs a clock crossing to the SDRAM's 100 MHz.
3. **Address map:** framebuffer at 128 MB and VGA memory at 144 MB move below 32 MB; the BIOS constant `CFG_MAX_MEM_MB`
   follows. 30 MB stay for the PC, 1.75 MB for the framebuffer, 256 KB for the VGA. **Done.**
4. **Picture:** upstream's 8-bit RGB with syncs into `dvi_out`. Two changes for a digital monitor, which tells modes apart by counting:
   the border is dark, and a frame has the standard 449 or 525 lines. Upstream makes two lines too few.
5. **CPU without x87. Done.**
6. **Yosys fixes.** One was found on the board: a table filled by a loop and then from a file kept only the loop's values, so the PC had
   no settings and 640 KB. `synth/check_roms.py` now compares the netlist's memories with their files. The others were found by the runs above: Xilinx primitives (`CARRY4`, `LUT6`: a portable branch is already there), a ROM
   forced into LUT RAM, three RAMs whose read-during-write order ECP5 does not define (palette, disk sector buffer, network card).
   For the first two, the simulation now returns rubbish on a colliding read (`RAM_COLLIDE`). Collisions happen (4 in the palette, some
   260 in the sector buffer in one disk test) and nothing uses what they read: the tests pass. The network card is not built.
7. **Sound:** the mixer's 16-bit samples to the 4-bit DAC pins.

From `../pccfpga`: `sdram_ctrl`, `sdram_pads`, `dvi_out`, `tmds_*`, `gpdi_out`, `fifo_async`, `reset_sync`, `pll_core`, the pin file. MIT,
the same author, and proven on this board at 100 MHz.

## Keyboard

Every source ends in open486's keyboard device, which takes ordinary scan codes, so the PC itself does not change.

1. **Serial, for first light:** the bytes of the board's USB serial port are typed as keys (`UART_KBD`, already used by the simulation).
   A terminal sends no key releases, so this is for the BIOS and DOS commands, not for games.
2. **USB on US2:** open486 has its own USB host, for low-speed (1.5 Mbit/s) devices only. The keyboards at hand are all full speed
   (12 Mbit/s), and neither the host nor most keyboards can change that, so the host learned full speed (`patches/0009`): a 48 MHz clock,
   a start-of-frame packet every millisecond, packets of up to 64 bytes. It takes low-speed devices as well. `sim/usb.sh` tests it
   against models of a plain keyboard, one with QMK firmware (three interfaces; the host reads the "boot" one) and a mouse, with clocks
   0.25 % off, slow answers and broken packets. By the board's schematic US2 passes on the 5 V, and the host's 15 k pull-downs are there.
   On the board a QMK keyboard (USB 1.1, 8-byte control packets, three interfaces) is found and types. **Not explained:** in its first
   minute it dropped off the bus eight times, after 0.1 to 21 seconds, each time just after a start-of-frame packet; the PC finds it again by
   itself. Later it stayed for as long as it was watched, with the pull-downs on or off alike, so they are not the reason; the plug's contact and
   the 5 V on US2 are left. A keyboard with cable and Bluetooth answered briefly, then kept both wires low. `tools/usb_test.py` records it all.
3. **Bluetooth through the ESP32,** later: see below.

## The ESP32

Not needed to boot. In order of value:

1. **Keyboard and mouse over Bluetooth LE,** sent to the FPGA as PS/2-style bytes over the two serial wires. This solves the
   one-USB-port problem, and `../blekbd` already covers much of the HID side (there as a device, here as a host).
2. **Clock from the network** for the PC's date.
3. **Copying disk images to the SD card over WiFi.** Only while the PC is held in reset, because they share the card.
4. **Network card backend.** Upstream has an NE2000, but its Ethernet PHY is missing here. Later, if ever.

The FPGA keeps the ESP32 off the SD pins: it holds it in reset (`wifi_en`). Own firmware later.

## Risks

| Risk | How likely, how bad | What to do |
|---|---|---|
| Too little logic left: runs take 15 minutes and more, some do not route | certain / medium | start from the lean build, add blocks back only when there is room. Look for savings in the CPU's memory unit. Last resort: z486's CPU, ~9k cells smaller |
| The clock stays at 36 to 40 MHz | medium / low: still a playable 486 | try Diamond for comparison, register the cache RAM outputs, then follow the worst paths |
| ~~Core 3 has no "no x87" mode~~ | solved in step 1 | `patches/0001`: x87 instructions do nothing and probes find no x87; with `CR0.EM` they fault, for emulators |
| Core 3 skips segment limit checks on data **[U]** | certain / small for DOS | a DOS extender or game that relies on the fault may misbehave. Windows 95 can hang on it. Upstream has the fix on its list |
| ~~The monitor refuses 70 Hz modes over DVI~~ | happened, solved | the first monitor takes 60 and 63 Hz only. The VGA now makes every frame 525 lines long (`patches/0008`), with the picture in the middle of 480; switch 1 on the board brings 70 Hz back |
| Upstream moves fast (100 MHz support and a floppy drive landed today) | certain / medium | keep our changes few and separate, and merge often |
| Block RAM behaves differently on ECP5 and hides a bug | possible / high | the same RTL runs upstream's self-tests in simulation, then on the board |

## Plan

Each step ends with something that can be seen or tested.

1. **SoC in simulation as it will be built:** no x87, 32 MB map, 64 KB L2, `sdram_ctrl` with the SDRAM model of `../pccfpga` behind the
   adapter. Done when upstream's disk test passes and FreeDOS boots. **Done,** see [What boots today](#what-boots-today).
2. **First light:** board top, BIOS from block RAM, 37.5 MHz, picture. Keyboard over the USB serial port (`UART_KBD`), so that no input
   hardware is needed yet. **Done** on 26 December 2026: BIOS screen on the monitor, 30,336 KB, Setup by serial keys.
3. **DOS from the SD card,** a full-speed USB keyboard on US2 (the host extended and tested in simulation first). Done when a real-mode
   game plays. **Done** on 27 December 2026: FreeDOS from the card, Kiloblaster with a QMK keyboard. The bitstream was a trial: its SDRAM side
   reached 98.7 of 100 MHz in the slow corner; two of the first three seeds did not route within 4000 s.
4. **Sound:** Sound Blaster and OPL3 on the jack. Done when a protected-mode game (Doom) plays with music.
5. **Mouse:** second USB port on GPIO, or the ESP32.
6. **Speed:** cut worst paths, try for 50 MHz and more.
7. Extras: floppy images, higher resolutions, sound over HDMI, network.
