# GFXBENCH: 2D graphics for games

How fast is this PC at what 2D games do? 31 tests in each of 320x240x8 (VGA mode X) and 640x480x8 (VESA), and 30 in 640x480x16: showing a back buffer, tile maps,
scrolling, sprites of all kinds, text, shapes, and three whole game scenes. Written with DJGPP and [Allegro 4.2.2](../gamedev/README.md).

```bash
dos/gfxbench/build.sh
tools/send.py build/gfxbench/bench/GFXBENCH 'C:\BENCH'
tools/send.py --quit build/gfxbench/GFXBENCH.BAT 'C:\BAT'
```

To replace an installed build, pass `--force` to both uploads. For a new card add `BENCH=build/gfxbench/bench` and the CWSDPMI package to `make_card.py`.

| In DOS | |
|---|---|
| `gfxbench` | all modes, two and a half minutes; Esc stops |
| `gfxbench 1 3` | only 320x240x8 and 640x480x16; no total then |
| `gfxbench 2 /step` | wait for a key after each test, to look at its picture |
| `gfxbench 2 3 /banked` | SVGA through the 64 KB window at A0000h |

The results are on the screen and in `C:\BENCH\GFXBENCH\GFXBENCH.LOG`.

## The score

A test's score is its rate against the reference, times 100. A mode's score is the weighted geometric mean of its tests, and the total that of the modes: 40 % for
320x240x8, 30 % for each of the others. So twice as fast at everything is 200. The weights are in the table of tests in [gfxbench.c](gfxbench.c): about a third of
each mode is sprites, a quarter the game scenes, 15 % showing the buffer and the tile map.

100 is la486 v0.6 at 50 MHz. To make another run the reference, build again after

```bash
dos/gfxbench/reference.py GFXBENCH.LOG 'my PC' > dos/gfxbench/reference.h
```

## la486 v0.6 at 50 MHz

| A second | 320x240x8 | 640x480x8 | 640x480x16 |
|---|---:|---:|---:|
| Show the back buffer, frames | 154.0 | 82.66 | 41.69 |
| Fill the screen, frames | 1,295 | 450.1 | 159.6 |
| Copy within video mem, frames | 110.2 | 18.98 | 9.48 |
| Dirty rects 32x32, blits | 4,299 | 6,003 | 4,593 |
| Sprites to the screen, sprites | 3,425 | 8,144 | 4,630 |
| Compiled, to screen, sprites | 25,569 | 35,699 | 21,315 |
| Hardware scrolling, frames | 1,837 | 2,672 | 2,565 |
| Palette fade, fades | 1,553 | 1,450 | - |
| Clear the buffer, frames | 1,675 | 448.3 | 159.0 |
| Tile map 16x16, frames | 59.42 | 15.28 | 14.22 |
| Masked tiles on top, frames | 174.0 | 43.51 | 33.63 |
| Shift by 4 pixels, frames | 221.0 | 49.67 | 29.81 |
| Sprites 16x16, sprites | 21,690 | 21,246 | 15,371 |
| Sprites 32x32, sprites | 6,879 | 6,831 | 4,624 |
| Sprites 64x64, sprites | 2,055 | 2,016 | 1,161 |
| Sprites, mirrored, sprites | 2,790 | 2,763 | 3,560 |
| Sprites, RLE, sprites | 15,550 | 15,225 | 10,172 |
| Sprites, compiled, sprites | 39,601 | 35,216 | 21,221 |
| Sprites, translucent, sprites | 4,562 | 4,416 | 753.1 |
| Sprites, 32 to 48, sprites | 2,753 | 2,754 | 2,050 |
| Sprites, rotated, sprites | 1,571 | 1,590 | 1,607 |
| Text 8x8, chars | 35,953 | 36,105 | 35,867 |
| Text with background, chars | 31,213 | 31,282 | 30,577 |
| Lines, lines | 6,887 | 6,774 | 6,495 |
| Filled boxes 32x32, boxes | 7,115 | 7,035 | 6,950 |
| Triangles, tris | 1,734 | 1,725 | 1,806 |
| Filled circles, circles | 6,606 | 6,538 | 6,690 |
| Particles, pixels | 278,683 | 261,537 | 247,587 |
| GAME: back buffer, frames | 29.00 | 9.51 | 7.62 |
| GAME: page flipping, frames | 18.22 | 10.39 | 9.20 |
| GAME: dirty rectangles, frames | 110.3 | 122.3 | 88.52 |

Two runs of the same program differ by less than 1 % in 90 of the 92 tests, by up to 4 % in the others, and by 0.2 % in the total. After a change of the program alone
single tests moved by up to 7 %, probably because code and data lie elsewhere in the caches: look at the total first.

## How it measures

Each test runs three times for 0.4 s, and the median counts. The time comes from the interval timer. Nothing waits for the monitor. Worth knowing:

- **Linear frame buffer.** Allegro 4.2 uses it only if the VESA BIOS has function 4F0Ah. la486's has it only after v0.6 (`patches/0028`). Where it is missing, GFXBENCH
  answers that call itself while the mode is set, and other Allegro programs get the window at A0000h, as with `/banked`. That costs most where sprites go straight to the screen: compiled ones drop to a
  sixth, small blits to half, page flipping at 8 bits from 10.4 to 6.4 frames. The scores are 85.7 and 87.7; at 16 bits without the three tests that need a second page, which does not fit in then.
- **Scrolling and page flips.** `scroll_screen()` always waits for the vertical retrace. GFXBENCH sets the start of the picture itself.
- **The palette fade** changes the colours about 25 times in each frame. A VGA shows a new palette at once, so there are horizontal bands of other brightness in the picture.
  They belong to the test. A game changes the palette once per frame, in the retrace.
- **Rotated sprites.** `rotate_sprite()` takes sine and cosine from the x87, which is emulated here: 105 sprites a second. GFXBENCH has a routine with integers, 15 times as fast.
