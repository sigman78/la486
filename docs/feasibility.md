# A 486 PC on the ULX3S: does it fit?

26 December 2026. Marks: **[M]** measured here with the open tools (yosys 0.72+30, nextpnr 0.11.1-207, speed grade 6),
**[U]** the upstream project's own number, **[E]** my estimate.

## Answer

**Yes: a 486SX-class PC at about 40 MHz fits the ULX3S, with the chip nearly full.** Start from open486.

- **Size.** Without x87, network, 2D accelerator, SVGA modes, CD menu and the second USB port, the whole PC takes 88.5 % of the logic
  **[M]**; with the board's own parts about 92 % **[E]**. With x87 it needs 121 % and does not fit **[M]**.
- **Speed.** That build places at 41 to 45 MHz untuned **[M]**. Doom at full detail should then run at about 20 fps **[E]**. Quake and
  other x87 programs are out.
- **Software.** The unmodified PC boots FreeDOS in simulation here **[M]**. Nothing has run on the board.
- **Main risks.** Logic is the tight resource, a mode without x87 has to be written into the CPU, and the monitor has to accept 70 Hz modes.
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
| Keyboard, mouse | one USB port (US2) wired to the FPGA | one low-speed device through an OTG adapter. The second needs GPIO wires or the ESP32 |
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
- the logic for a proper no-x87 mode. The x87 is an empty module here, so a little of the CPU around it may have been optimized away too

| Build **[M]** | Cells | EBR of 208 | Multipliers | Result |
|---|---|---|---|---|
| core 3, no x87 | 47,403 (57 %) | 47 | 4 | places, 42 to 45 MHz |
| core 3 with x87 | 65,665 (79 %) | 58 | 24 | places, 39 MHz |
| whole PC with x87, L2 128 KB, no network | 100,998 (121 %) | 177 | 46 | **does not fit** |
| whole PC, no x87, L2 64 KB, no network | 83,014 (99 %) | 131 | 26 | not routed after 25 minutes, two runs: too full |
| the same without 2D accelerator, SVGA modes, CD menu, second USB port | 74,063 (89 %) | 118 | 16 | places, 40.7 and 44.9 MHz. A third run was still routing after 20 minutes |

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

Core 3 as it is places at 42 to 45 MHz and the lean PC at 41 to 45 MHz, so the PC around the CPU does not slow it down. In all four
runs of core 3 the worst path starts at the output of a level 1 cache RAM, and 59 to 68 % of its time is wiring. The RAM alone takes
5.6 ns to answer, a quarter of the period: its output register would cut that, for one more pipeline step. So **40 MHz is the
realistic start, 50 MHz a fair goal for tuning [E]**. Upstream's 100 MHz is out of reach.

What 40 MHz means for games: upstream's 100 MHz results **[U]** scaled down with the clock **[E]**.

| | 100 MHz, Arty **[U]** | 40 MHz **[E]** |
|---|---|---|
| TOPBENCH | 471 | ~190. Upstream puts a fast 486DX2-66 at 173 |
| 3DBench 1.0c | 95.6 | ~38 |
| Doom, full detail | 50.4 fps | ~20 fps |

A smaller L2 pulls these down a little, memory that is relatively faster pushes them up. Quake and other x87 programs do not run.

**Memory latency is not worse than upstream's.** A 16-byte line is 8 words from this SDRAM. With `sdram_ctrl` at 100 MHz that is
about 6 + 8 clocks in an open row and 5 more in a closed one, plus the clock crossing: 0.2 to 0.25 µs **[E]**. Upstream measured
0.27 µs for a line through the Xilinx controller on DDR3 **[U]**. Bandwidth is lower, but the display needs only 36 MB/s in
mode 13h **[U]** of the 200.

## What boots today

Upstream's whole PC, unchanged (x87, 128 MB, 128 KB of L2, DDR3 model), runs in Verilator on this machine **[M]**:

- its BIOS and VGA BIOS build from source with the tools already here
- its BIOS disk test (`INT 13h / 15h / 16h / 1Ah`) ends with PASS
- FreeDOS 1.3 boots from an emulated SD card: kernel, HimemX, then the FreeCom shell working through its startup file after 160 million
  clocks. The run ended there, before a prompt. It took 17 minutes for 3 seconds of PC time

This shows the starting point is sound. It says nothing yet about a build without x87, with 32 MB, or on the ECP5.

## What the port consists of

1. **Board top** (new, replaces `arty_pc_top.v`): PLLs, resets, pins, `USRMCLK` for the flash. All needed clocks exist: 40, 100 and
   12 MHz from one PLL; 28.33 MHz pixels with a 141.7 MHz shift clock, and 25.0 / 125 MHz (0.7 % under the VGA standard), from two others.
2. **SDRAM adapter** (new, small): upstream's cache asks for whole 128-bit lines with byte masks through one port
   (`ddr3_lite_app.v` is the example to follow). `sdram_ctrl` from `../pccfpga` already has byte masks and streams a row.
   The cache's memory side reached 78 MHz when asked for 45 **[M]**, so it needs a clock crossing to the SDRAM's 100 MHz.
3. **Address map:** framebuffer at 128 MB and VGA memory at 144 MB move below 32 MB; the BIOS constant `CFG_MAX_MEM_MB`
   follows. About 29 MB stay for DOS.
4. **Picture:** upstream's 8-bit RGB with syncs into `dvi_out`.
5. **CPU without x87.**
6. **Yosys fixes,** all found by the runs above: Xilinx primitives (`CARRY4`, `LUT6`: a portable branch is already there), a ROM
   forced into LUT RAM, three RAMs whose read-during-write order ECP5 does not define (palette, disk sector buffer, network card).
   The first two were declared collision-free for the size measurement; the port has to prove that or add a bypass.
7. **Sound:** the mixer's 16-bit samples to the 4-bit DAC pins.

From `../pccfpga`: `sdram_ctrl`, `sdram_pads`, `dvi_out`, `tmds_*`, `gpdi_out`, `fifo_async`, `reset_sync`, `pll_core`, the pin file. MIT,
the same author, and proven on this board at 100 MHz.

## The ESP32

Not needed to boot. In order of value:

1. **Keyboard and mouse over Bluetooth LE,** sent to the FPGA as PS/2-style bytes over the two serial wires. This solves the
   one-USB-port problem, and `../blekbd` already covers much of the HID side (there as a device, here as a host).
2. **Clock from the network** for the PC's date.
3. **Copying disk images to the SD card over WiFi.** Only while the PC is held in reset, because they share the card.
4. **Network card backend.** Upstream has an NE2000, but its Ethernet PHY is missing here. Later, if ever.

The FPGA must keep the ESP32 off the SD pins: hold it in reset (`wifi_en`) at first, own firmware later.

## Risks

| Risk | How likely, how bad | What to do |
|---|---|---|
| Too little logic left: runs take 15 minutes and more, some do not route | certain / medium | start from the lean build, add blocks back only when there is room. Look for savings in the CPU's memory unit. Last resort: z486's CPU, ~9k cells smaller |
| The clock stays near 40 MHz | medium / low: still a playable 486 | register the cache RAM outputs, then follow the worst paths |
| Core 3 has no "no x87" mode | certain / small | `CR0.EM` forced on gives a clean "no coprocessor" fault, but programs that probe with `FNINIT` / `FNSTSW` without a handler need a quiet reply. Core 2 has such a mode to copy |
| Core 3 skips segment limit checks on data **[U]** | certain / small for DOS | a DOS extender or game that relies on the fault may misbehave. Windows 95 can hang on it. Upstream has the fix on its list |
| The monitor refuses 70 Hz modes over DVI | possible / medium | test early with a pattern: 640x400 and 720x400 at 70 Hz. Fallback: 8-dot text, or a 60 Hz mode from a line buffer |
| Upstream moves fast (100 MHz support and a floppy drive landed today) | certain / medium | keep our changes few and separate, and merge often |
| Block RAM behaves differently on ECP5 and hides a bug | possible / high | the same RTL runs upstream's self-tests in simulation, then on the board |

## Plan

Each step ends with something that can be seen or tested.

1. **SoC in simulation as it will be built:** no x87, 32 MB map, 64 KB L2, `sdram_ctrl` with the SDRAM model of `../pccfpga` behind the
   adapter. Done when upstream's disk test passes and FreeDOS boots.
2. **First light:** board top, BIOS from flash, 40 MHz, picture. Done when the BIOS screen shows on the monitor. Keyboard over
   the USB serial port (`UART_KBD`), so that no input hardware is needed yet.
3. **DOS from the SD card,** a USB keyboard on US2. Done when a real-mode game plays.
4. **Sound:** Sound Blaster and OPL3 on the jack. Done when a protected-mode game (Doom) plays with music.
5. **Mouse:** second USB port on GPIO, or the ESP32.
6. **Speed:** cut worst paths, try for 50 MHz and more.
7. Extras: floppy images, higher resolutions, sound over HDMI, network.
