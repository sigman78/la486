/* GFXBENCH: how fast is this PC at what 2D games do? DJGPP and Allegro 4.

     gfxbench              all three modes, about two and a half minutes; Esc stops
     gfxbench 1 3          only these: 1 = 320x240x8 (mode X), 2 = 640x480x8, 3 = 640x480x16 (VESA)
     gfxbench 2 /step      wait for a key after each test, to look at its picture
     gfxbench 2 /banked    SVGA through the 64 KB window at A0000h, not the linear frame buffer

   Results: GFXBENCH.LOG in the current folder, a table on the screen, and a summary on the DOS screen.

   Every test runs three times for 0.4 s after a trial run that finds the count, and the median counts. Nothing waits for the
   monitor. A test's score is its rate against the one in reference.h, times 100. A mode's score is the weighted geometric mean of
   its tests, the total that of the modes. So twice as fast at everything is 200, and no single test can carry the result.

   The time comes from uclock(), the PC's interval timer. So Allegro's own timer, which would reprogram it, stays off. */
#include <allegro.h>
#include <allegro/internal/aintern.h>
#include <allegro/internal/aintvga.h>                    /* _crtc */
#include <conio.h>
#include <dpmi.h>
#include <go32.h>
#include <math.h>
#include <pc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/movedata.h>
#include <time.h>
#include <unistd.h>

#define VERSION "1.0"
#define MODES 3
#define PLACES 256                                       /* a power of two */
#define MAP 64                                           /* tiles on a side, a power of two */
#define OBJECTS 24
#define BULLETS 16
#define MOVERS 16

static const struct { const char *name, *kind; int w, h, bits, weight; } modes[MODES] = {
    {"320x240x8",  "VGA",  320, 240,  8, 40},
    {"640x480x8",  "SVGA", 640, 480,  8, 30},
    {"640x480x16", "SVGA", 640, 480, 16, 30},
};

static int W, H, bits, pages;
static BITMAP *back, *scenery, *page[2];                 /* page: halves of the video memory, the first one is shown */
static BITMAP *tile[16], *bush[4], *ball16[4], *ball32[4], *ball64[4];
static RLE_SPRITE *rle32[4];
static COMPILED_SPRITE *compiled32[4], *video32[4];      /* for the memory, and for the screen: that one is planar in mode X */
static unsigned char ground[MAP][MAP], plants[MAP][MAP];
static int px[PLACES], py[PLACES], qx[PLACES], qy[PLACES];
static PALETTE colours, dimmed;
static COLOR_MAP halves;
static int white, dark, paint[4];

/* ---- the linear frame buffer ----

   Allegro 4.2 takes it only from a VESA BIOS with function 4F0Ah, which hands out 32-bit code for the bank, the start of the picture and
   the palette. The BIOS of la486 up to v0.6 has the linear frame buffer but not this function. There, for as long as Allegro sets a mode,
   this is in front of interrupt 10h and answers it. The first two do nothing: a linear mode has no banks, and show_from() asks the BIOS. */
extern char answer[], answer_next[], answer_end[];
asm("   .text\n"
    "_answer: .code16\n"
    "   cmpw $0x4F0A, %ax\n"
    "   je 1f\n"
    "   .byte 0xEA\n"                                   /* jmp far, to the BIOS */
    "_answer_next: .long 0\n"
    "1: pushw %cs\n"
    "   popw %es\n"
    "   movw $(answer_table - _answer), %di\n"
    "   movw $(_answer_end - answer_table), %cx\n"
    "   movw $0x004F, %ax\n"
    "   iret\n"
    "   .code32\n"
    "answer_table: .word 2f - answer_table, 2f - answer_table, 3f - answer_table, 0\n"
    "2: ret\n"
    "3: pushal\n"                                        /* CX colours from DX on, at ES:EDI: blue, green, red, nothing */
    "   movzwl %cx, %ecx\n"
    "   movb %dl, %al\n"
    "   movw $0x3C8, %dx\n"
    "   outb %al, %dx\n"
    "   incl %edx\n"
    "4: movb %es:2(%edi), %al\n"
    "   outb %al, %dx\n"
    "   movb %es:1(%edi), %al\n"
    "   outb %al, %dx\n"
    "   movb %es:(%edi), %al\n"
    "   outb %al, %dx\n"
    "   addl $4, %edi\n"
    "   loop 4b\n"
    "   popal\n"
    "   ret\n"
    "_answer_end:\n");

static int banked;

/* set_gfx_mode() for SVGA: with the linear frame buffer if there is one, and two pages high if they fit in. */
static int set_svga(int w, int h)
{
    static const int linear_first[] = {GFX_VESA2L, GFX_VESA3, GFX_VESA2B, GFX_VESA1, 0}, window[] = {GFX_VESA1, 0};
    const int *card = banked ? window : linear_first;
    __dpmi_raddr before;
    __dpmi_regs r;
    int segment = 0, selector = 0, done = FALSE;
    memset(&r, 0, sizeof(r));
    r.x.ax = 0x4F0A;
    __dpmi_int(0x10, &r);
    if (r.x.ax != 0x004F && !banked && (segment = __dpmi_allocate_dos_memory((answer_end - answer + 15) / 16, &selector)) > 0) {
        __dpmi_raddr here;
        __dpmi_get_real_mode_interrupt_vector(0x10, &before);
        dosmemput(answer, answer_end - answer, segment * 16);
        dosmemput(&before.offset16, 2, segment * 16 + (answer_next - answer));
        dosmemput(&before.segment, 2, segment * 16 + (answer_next - answer) + 2);
        here.segment = segment;
        here.offset16 = 0;
        __dpmi_set_real_mode_interrupt_vector(0x10, &here);
    }
    for (; *card && !done; card++)
        done = set_gfx_mode(*card, w, h, w, 2 * h) == 0 || set_gfx_mode(*card, w, h, 0, 0) == 0;
    if (segment > 0) {
        __dpmi_set_real_mode_interrupt_vector(0x10, &before);
        __dpmi_free_dos_memory(selector);
    }
    return done;
}

/* ---- what is drawn: made here, the same on every PC ---- */

static unsigned seed;

static int rnd(int below)
{
    seed = seed * 1103515245u + 12345;
    return (seed >> 16) % below;
}

/* 0-255 each. With 256 colours the number is RRRGGGBB; 0 is transparent, so black is a very dark grey there. */
static int colour(int r, int g, int b)
{
    int c;
    r = MID(0, r, 255); g = MID(0, g, 255); b = MID(0, b, 255);
    if (bits == 16)
        return makecol16(r, g, b);
    c = (r >> 5) << 5 | (g >> 5) << 2 | b >> 6;
    return c ? c : 0x24;
}

static void make_palette(void)
{
    int a, b;
    for (a = 0; a < 256; a++) {
        colours[a].r = (a >> 5) * 63 / 7;
        colours[a].g = (a >> 2 & 7) * 63 / 7;
        colours[a].b = (a & 3) * 21;
        dimmed[a].r = colours[a].r * 3 / 4;
        dimmed[a].g = colours[a].g * 3 / 4;
        dimmed[a].b = colours[a].b * 3 / 4;
    }
    for (a = 0; a < 256; a++)                            /* the mean of two colours, for translucent sprites */
        for (b = 0; b < 256; b++)
            halves.data[a][b] = (((a >> 5) + (b >> 5) + 1) >> 1) << 5 | (((a >> 2 & 7) + (b >> 2 & 7) + 1) >> 1) << 2
                                | ((a & 3) + (b & 3) + 1) >> 1;
    for (b = 0; b < 256; b++)
        halves.data[0][b] = b;                           /* Allegro asks the table for transparent pixels, too */
    color_map = &halves;
}

/* A ball with the light from the upper left: 78 % of the square, the rest is transparent. */
static BITMAP *make_ball(int size, int r, int g, int b)
{
    BITMAP *s = create_bitmap(size, size);
    int x, y, dx, dy, light;
    clear_to_color(s, bitmap_mask_color(s));
    for (y = 0; y < size; y++)
        for (x = 0; x < size; x++) {
            dx = 2 * x + 1 - size;
            dy = 2 * y + 1 - size;
            if (dx * dx + dy * dy > size * size)
                continue;
            dx += size / 2;
            dy += size / 2;
            light = 300 - 260 * (dx * dx + dy * dy) / (size * size * 2);
            putpixel(s, x, y, colour(r * light / 256, g * light / 256, b * light / 256));
        }
    return s;
}

static void make_art(void)
{
    static const unsigned char ink[4][3] = {{255, 90, 60}, {90, 220, 90}, {110, 150, 255}, {255, 220, 70}};
    int i, j, x, y, v;
    seed = 486;
    white = colour(255, 255, 255);
    dark = colour(40, 40, 70);
    for (i = 0; i < 16; i++) {
        tile[i] = create_bitmap(16, 16);
        for (y = 0; y < 16; y++)
            for (x = 0; x < 16; x++) {
                v = rnd(40) + (x == 0 || y == 0 ? 35 : 0) - (x == 15 || y == 15 ? 25 : 0);
                putpixel(tile[i], x, y, colour(40 + i * 3 + v, 60 + (i & 3) * 14 + v, 90 - i * 2 + v));
            }
    }
    for (i = 0; i < 4; i++) {
        bush[i] = create_bitmap(16, 16);
        clear_to_color(bush[i], bitmap_mask_color(bush[i]));
        for (j = 0; j < 14; j++)
            circlefill(bush[i], rnd(16), rnd(16), 1 + rnd(2), colour(20 + rnd(50), 110 + rnd(120), 30));
        paint[i] = colour(ink[i][0], ink[i][1], ink[i][2]);
        ball16[i] = make_ball(16, ink[i][0], ink[i][1], ink[i][2]);
        ball32[i] = make_ball(32, ink[i][0], ink[i][1], ink[i][2]);
        ball64[i] = make_ball(64, ink[i][0], ink[i][1], ink[i][2]);
        rle32[i] = get_rle_sprite(ball32[i]);
        compiled32[i] = get_compiled_sprite(ball32[i], FALSE);
        video32[i] = get_compiled_sprite(ball32[i], is_planar_bitmap(screen));
    }
    for (y = 0; y < MAP; y++)
        for (x = 0; x < MAP; x++) {
            ground[y][x] = rnd(16);
            plants[y][x] = rnd(100) < 35 ? 1 + rnd(4) : 0;
        }
}

static void free_art(void)
{
    int i;
    for (i = 0; i < 16; i++)
        destroy_bitmap(tile[i]);
    for (i = 0; i < 4; i++) {
        destroy_bitmap(bush[i]);
        destroy_bitmap(ball16[i]);
        destroy_bitmap(ball32[i]);
        destroy_bitmap(ball64[i]);
        destroy_rle_sprite(rle32[i]);
        destroy_compiled_sprite(compiled32[i]);
        destroy_compiled_sprite(video32[i]);
    }
}

/* ---- the tests: each does its work n times ---- */

#define EACH(what) int i; for (i = 0; i < n; i++) { int p = i & (PLACES - 1); (void)p; what; }

/* video memory */
static void t_show(int n)        { EACH(blit(back, page[0], 0, 0, 0, 0, W, H)) }
static void t_fill(int n)        { EACH(clear_to_color(page[0], dark)) }
static void t_copy(int n)        { EACH(blit(page[1], page[0], 0, 0, 0, 0, W, H)) }
static void t_dirty(int n)       { EACH(blit(back, page[0], px[p], py[p], px[p], py[p], 32, 32)) }
static void t_vsprite(int n)     { EACH(draw_sprite(page[0], ball32[i & 3], px[p], py[p])) }
static void t_vcompiled(int n)   { EACH(draw_compiled_sprite(page[0], video32[i & 3], px[p], py[p])) }

/* The picture starts at this line of the video memory. scroll_screen() of Allegro 4.2 would wait for the vertical retrace each time,
   in mode X and after the VESA BIOS alike. */
static void show_from(int y)
{
    if (is_planar_bitmap(screen)) {
        int start = y * (VIRTUAL_W / 4);
        outportw(_crtc, (start & 0xFF00) | 0x0C);
        outportw(_crtc, (start & 0xFF) << 8 | 0x0D);
    } else {
        __dpmi_regs r;
        memset(&r, 0, sizeof(r));
        r.x.ax = 0x4F07;
        r.x.dx = y;
        __dpmi_int(0x10, &r);
    }
}

/* A map that moves down by changing where the picture starts. Only the row of tiles that comes in is drawn, and once more
   a page below, where the picture goes on after the jump from the top to the middle of the memory. */
static void t_hwscroll(int n)
{
    static int y;
    int x, row;
    while (n--) {
        y = y < 2 ? y + H - 2 : y - 2;
        row = (y & 15) == 14 ? y & ~15 : (y & 15) == 0 ? y + H : -1;
        if (row >= 0)
            for (x = 0; x < W; x += 16)
                blit(tile[ground[(y >> 4) & (MAP - 1)][x >> 4]], screen, 0, 0, x, row, 16, 16);
        show_from(y);
    }
}

static void t_palette(int n)
{
    PALETTE now;
    EACH(fade_interpolate(colours, dimmed, now, i & 63, 0, 255); set_palette_range(now, 0, 255, FALSE))
}

/* the back buffer */
static void layer(BITMAP *to, int sx, int sy, int behind)
{
    int x, y, t, tx, ty;
    for (y = -(sy & 15), ty = sy >> 4; y < H; y += 16, ty++)
        for (x = -(sx & 15), tx = sx >> 4; x < W; x += 16, tx++)
            if (behind)
                blit(tile[ground[ty & (MAP - 1)][tx & (MAP - 1)]], to, 0, 0, x, y, 16, 16);
            else if ((t = plants[ty & (MAP - 1)][tx & (MAP - 1)]) != 0)
                draw_sprite(to, bush[t - 1], x, y);
}

static void t_clear(int n)       { EACH(clear_to_color(back, dark)) }
static void t_tiles(int n)       { EACH(layer(back, 3 * i, i, TRUE)) }
static void t_plants(int n)      { EACH(layer(back, 3 * i, i, FALSE)) }
static void t_shift(int n)       { EACH(if (i & 1) blit(back, back, 4, 0, 0, 0, W - 4, H); else blit(back, back, 0, 0, 4, 0, W - 4, H)) }
static void t_sprite16(int n)    { EACH(draw_sprite(back, ball16[i & 3], px[p], py[p])) }
static void t_sprite32(int n)    { EACH(draw_sprite(back, ball32[i & 3], px[p], py[p])) }
static void t_sprite64(int n)    { EACH(draw_sprite(back, ball64[i & 3], px[p], py[p])) }
static void t_flipped(int n)     { EACH(draw_sprite_h_flip(back, ball32[i & 3], px[p], py[p])) }
static void t_rle(int n)         { EACH(draw_rle_sprite(back, rle32[i & 3], px[p], py[p])) }
static void t_compiled(int n)    { EACH(draw_compiled_sprite(back, compiled32[i & 3], px[p], py[p])) }
static void t_translucent(int n) { EACH(draw_trans_sprite(back, ball32[i & 3], px[p], py[p])) }
static void t_scaled(int n)      { EACH(stretch_sprite(back, ball32[i & 3], px[p], py[p], 48, 48)) }

/* Allegro's rotate_sprite() takes sine and cosine from the x87, so without one it would time the emulator: 0.1 million pixels a
   second. This is how a game for such a PC does it: integers, a table of sines, and a size that is a power of two. */
static void turned(BITMAP *to, BITMAP *from, int x, int y, fixed angle)
{
    const int size = from->w, c = fixcos(angle), s = fixsin(angle);
    const unsigned limit = size << 16;
    int i, j, u, v, dot;
    for (j = 0; j < size; j++) {
        u = (size << 15) - size / 2 * c - (j - size / 2) * s;
        v = (size << 15) - size / 2 * s + (j - size / 2) * c;
        if (bits == 8) {
            unsigned char *out = to->line[y + j] + x;
            for (i = 0; i < size; i++, u += c, v += s)
                if ((unsigned)(u | v) < limit && (dot = from->line[v >> 16][u >> 16]) != MASK_COLOR_8)
                    out[i] = dot;
        } else {
            unsigned short *out = (unsigned short *)to->line[y + j] + x;
            for (i = 0; i < size; i++, u += c, v += s)
                if ((unsigned)(u | v) < limit && (dot = ((unsigned short *)from->line[v >> 16])[u >> 16]) != MASK_COLOR_16)
                    out[i] = dot;
        }
    }
}

static void t_rotated(int n)     { EACH(turned(back, ball32[i & 3], px[p], py[p], itofix(i * 5 & 255))) }

#define LINE_OF_TEXT "SCORE 012345 LIVES 03 STAGE 4-8!"  /* 32 characters */
static void t_text(int n)        { EACH(textout_ex(back, font, LINE_OF_TEXT, px[p], py[p], paint[i & 3], -1)) }
static void t_textbox(int n)     { EACH(textout_ex(back, font, LINE_OF_TEXT, px[p], py[p], white, dark)) }
static void t_lines(int n)       { EACH(line(back, px[p], py[p], px[p] + qx[p], py[p] + qy[p], paint[i & 3])) }
static void t_boxes(int n)       { EACH(rectfill(back, px[p], py[p], px[p] + 31, py[p] + 31, paint[i & 3])) }
static void t_triangles(int n)   { EACH(triangle(back, px[p], py[p], px[p] + 31, py[p] + 15, px[p] + 7, py[p] + 31, paint[i & 3])) }
static void t_circles(int n)     { EACH(circlefill(back, px[p] + 16, py[p] + 16, 15, paint[i & 3])) }
static void t_particles(int n)   { EACH(putpixel(back, px[p] + (i >> 8 & 31), py[p] + (i >> 13 & 31), paint[i & 3])) }

/* whole frames of a game */
static int bounce(int v, int range)
{
    v %= 2 * range;
    return v < range ? v : 2 * range - v;
}

static void frame(BITMAP *to, int f)
{
    int i;
    layer(to, f, f >> 1, TRUE);
    layer(to, 2 * f, f, FALSE);
    for (i = 0; i < OBJECTS; i++)
        draw_sprite(to, ball32[i & 3], (i * 61 + f * (1 + (i & 3))) % (W + 32) - 32, bounce(i * 47 + f, H - 32));
    for (i = 0; i < BULLETS; i++)
        draw_sprite(to, ball16[i & 3], (i * 97 + f * 6) % (W + 16) - 16, 16 + i * 29 % (H - 32));
    rectfill(to, 0, 0, W - 1, 11, dark);
    textprintf_ex(to, font, 4, 2, white, -1, "SCORE %06d  LIVES 03", f);
    textprintf_right_ex(to, font, W - 5, 2, paint[3], -1, "STAGE %d", f >> 8);
}

static void g_buffer(int n)      { EACH(frame(back, i); blit(back, page[0], 0, 0, 0, 0, W, H)) }
static void g_flip(int n)        { EACH(frame(page[~i & 1], i); show_from((~i & 1) * H)) }

/* A still picture: only what is under and around the moving sprites is put right and shown. */
static int was_x[MOVERS], was_y[MOVERS];

static void g_dirty(int n)
{
    static int f;
    int i, x[MOVERS], y[MOVERS], left, top;
    while (n--) {
        f++;
        for (i = 0; i < MOVERS; i++)
            blit(scenery, back, was_x[i], was_y[i], was_x[i], was_y[i], 32, 32);
        for (i = 0; i < MOVERS; i++) {
            x[i] = bounce(i * 61 + f * (1 + (i & 1)), W - 32);
            y[i] = bounce(i * 47 + f, H - 32);
            draw_sprite(back, ball32[i & 3], x[i], y[i]);
        }
        for (i = 0; i < MOVERS; i++) {
            left = MIN(x[i], was_x[i]);
            top = MIN(y[i], was_y[i]);
            blit(back, page[0], left, top, left, top, ABS(x[i] - was_x[i]) + 32, ABS(y[i] - was_y[i]) + 32);
            was_x[i] = x[i];
            was_y[i] = y[i];
        }
    }
}

/* ---- the list ---- */

enum { MEMORY, VIDEO };                                  /* where it draws: a picture in memory is shown before it is timed */
#define FRAME (-1)

static const struct test {
    const char *name, *unit;
    void (*run)(int n);
    int where, room, room_h;                             /* the size that has to fit in around a place */
    int units, pixels;                                   /* of each time; FRAME: the screen's */
    int weight, only_bits, pages;                        /* pages: of video memory that it needs */
} tests[] = {
    {"Show the back buffer",   "frames/s",  t_show,        VIDEO,    0,  0,  1, FRAME, 30, 0},
    {"Fill the screen",        "frames/s",  t_fill,        VIDEO,    0,  0,  1, FRAME,  5, 0},
    {"Copy within video mem",  "frames/s",  t_copy,        VIDEO,    0,  0,  1, FRAME, 10, 0, 2},
    {"Dirty rects 32x32",      "blits/s",   t_dirty,       VIDEO,   32, 32,  1,  1024, 15, 0},
    {"Sprites to the screen",  "sprites/s", t_vsprite,     VIDEO,   32, 32,  1,  1024, 10, 0},
    {"Compiled, to screen",    "sprites/s", t_vcompiled,   VIDEO,   32, 32,  1,  1024, 10, 0},
    {"Hardware scrolling",     "frames/s",  t_hwscroll,    VIDEO,    0,  0,  1,     0, 10, 0, 2},
    {"Palette fade",           "fades/s",   t_palette,     VIDEO,    0,  0,  1,     0,  5, 8},
    {"Clear the buffer",       "frames/s",  t_clear,       MEMORY,   0,  0,  1, FRAME,  5, 0},
    {"Tile map 16x16",         "frames/s",  t_tiles,       MEMORY,   0,  0,  1, FRAME, 30, 0},
    {"Masked tiles on top",    "frames/s",  t_plants,      MEMORY,   0,  0,  1,     0, 15, 0},
    {"Shift by 4 pixels",      "frames/s",  t_shift,       MEMORY,   0,  0,  1, FRAME, 10, 0},
    {"Sprites 16x16",          "sprites/s", t_sprite16,    MEMORY,  16, 16,  1,   256, 15, 0},
    {"Sprites 32x32",          "sprites/s", t_sprite32,    MEMORY,  32, 32,  1,  1024, 30, 0},
    {"Sprites 64x64",          "sprites/s", t_sprite64,    MEMORY,  64, 64,  1,  4096, 10, 0},
    {"Sprites, mirrored",      "sprites/s", t_flipped,     MEMORY,  32, 32,  1,  1024, 10, 0},
    {"Sprites, RLE",           "sprites/s", t_rle,         MEMORY,  32, 32,  1,  1024, 10, 0},
    {"Sprites, compiled",      "sprites/s", t_compiled,    MEMORY,  32, 32,  1,  1024, 10, 0},
    {"Sprites, translucent",   "sprites/s", t_translucent, MEMORY,  32, 32,  1,  1024, 10, 0},
    {"Sprites, 32 to 48",      "sprites/s", t_scaled,      MEMORY,  48, 48,  1,  2304, 10, 0},
    {"Sprites, rotated",       "sprites/s", t_rotated,     MEMORY,  32, 32,  1,  1024,  5, 0},
    {"Text 8x8",               "chars/s",   t_text,        MEMORY, 256,  8, 32,  2048, 15, 0},
    {"Text with background",   "chars/s",   t_textbox,     MEMORY, 256,  8, 32,  2048,  5, 0},
    {"Lines",                  "lines/s",   t_lines,       MEMORY,  64, 64,  1,     0,  5, 0},
    {"Filled boxes 32x32",     "boxes/s",   t_boxes,       MEMORY,  32, 32,  1,  1024,  5, 0},
    {"Triangles",              "tris/s",    t_triangles,   MEMORY,  32, 32,  1,     0,  5, 0},
    {"Filled circles",         "circles/s", t_circles,     MEMORY,  32, 32,  1,     0,  5, 0},
    {"Particles",              "pixels/s",  t_particles,   MEMORY,  32, 32,  1,     1,  5, 0},
    {"GAME: back buffer",      "frames/s",  g_buffer,      VIDEO,    0,  0,  1, FRAME, 60, 0},
    {"GAME: page flipping",    "frames/s",  g_flip,        VIDEO,    0,  0,  1, FRAME, 20, 0, 2},
    {"GAME: dirty rectangles", "frames/s",  g_dirty,       VIDEO,    0,  0,  1,     0, 20, 0},
};
#define TESTS ((int)(sizeof(tests) / sizeof(tests[0])))

static const struct { const char *name; double rate[MODES]; } reference[] = {
#include "reference.h"
};

static double rates[TESTS][MODES], scores[TESTS][MODES], mode_score[MODES], total;
static int step;
static FILE *out;

/* ---- measuring ---- */

static int stopped(void)
{
    int esc = FALSE;
    while (kbhit())
        if (getch() == 27)
            esc = TRUE;
    return esc;
}

static uclock_t timed(const struct test *t, int n)
{
    uclock_t start = uclock();
    t->run(n);
    return uclock() - start;
}

static void prepare(const struct test *t, int m, int number)
{
    int i;
    seed = 320240;
    for (i = 0; i < PLACES; i++) {
        px[i] = rnd(W - MAX(t->room, 1) + 1);
        py[i] = 12 + rnd(H - 12 - MAX(t->room_h, 1) + 1);
        qx[i] = rnd(64);
        qy[i] = rnd(64);
    }
    for (i = 0; i < MOVERS; i++) {
        was_x[i] = bounce(i * 61, W - 32);
        was_y[i] = bounce(i * 47, H - 32);
    }
    blit(scenery, back, 0, 0, 0, 0, W, H);
    blit(scenery, page[0], 0, 0, 0, 0, W, H);
    blit(scenery, page[1], 0, 0, 0, 0, W, H);
    rectfill(page[0], 0, 0, W - 1, 11, dark);
    textprintf_ex(page[0], font, 4, 2, white, -1, "%s %d/%d %s", modes[m].name, number + 1, TESTS, t->name);
}

/* Times a second. */
static double measure(const struct test *t)
{
    double rate[3], swap;
    uclock_t took;
    int i, n = 1;
    while ((took = timed(t, n)) < UCLOCKS_PER_SEC / 10)
        n = took < UCLOCKS_PER_SEC / 500 ? n * 16 : (int)((long long)n * (UCLOCKS_PER_SEC / 7) / took) + 1;
    if (t->where == MEMORY)
        blit(back, page[0], 0, 12, 0, 12, W, H - 12);
    n = (int)((long long)n * (UCLOCKS_PER_SEC * 2 / 5) / took) + 1;
    for (i = 0; i < 3; i++)
        rate[i] = (double)n * UCLOCKS_PER_SEC / (double)timed(t, n);
#define ORDER(a, b) if (rate[a] > rate[b]) { swap = rate[a]; rate[a] = rate[b]; rate[b] = swap; }
    ORDER(0, 1) ORDER(1, 2) ORDER(0, 1)
    return rate[1];
}

static double against(const char *name, int m, double rate)
{
    unsigned i;
    for (i = 0; i < sizeof(reference) / sizeof(reference[0]); i++)
        if (!strcmp(reference[i].name, name) && reference[i].rate[m] > 0)
            return 100.0 * rate / reference[i].rate[m];
    return 0;
}

static const char *text_of(double v, const char *format)
{
    static char text[4][16];
    static int k;
    k = (k + 1) & 3;
    if (v <= 0)
        strcpy(text[k], "-");
    else
        sprintf(text[k], format, v);
    return text[k];
}

static const char *number(double v) { return text_of(v, v < 100 ? "%.2f" : v < 1000 ? "%.1f" : "%.0f"); }
static const char *points(double v) { return text_of(v, "%.1f"); }

static void keep(void)                                   /* on the disk now, also if the next test never ends */
{
    fflush(out);
    fsync(fileno(out));
}

static int start_mode(int m)
{
    W = modes[m].w;
    H = modes[m].h;
    bits = modes[m].bits;
    set_color_depth(bits);
    if (W == 320 ? set_gfx_mode(GFX_MODEX, W, H, W, 2 * H) != 0 : !set_svga(W, H))
        return FALSE;
    pages = VIRTUAL_H >= 2 * H ? 2 : 1;
    if (bits == 8)
        set_palette_range(colours, 0, 255, FALSE);
    set_trans_blender(0, 0, 0, 128);
    page[0] = create_sub_bitmap(screen, 0, 0, W, H);
    page[1] = create_sub_bitmap(screen, 0, pages > 1 ? H : 0, W, H);
    back = create_bitmap(W, H);
    scenery = create_bitmap(W, H);
    make_art();
    layer(scenery, 0, 0, TRUE);
    return TRUE;
}

static void end_mode(void)
{
    free_art();
    destroy_bitmap(scenery);
    destroy_bitmap(back);
    destroy_bitmap(page[1]);
    destroy_bitmap(page[0]);
}

/* FALSE: Esc */
static int run_mode(int m)
{
    double sum = 0, weights = 0, rate;
    int i, pixels, go_on = TRUE;
    if (!start_mode(m)) {
        fprintf(out, "\n[%s] not available: %s\n", modes[m].name, allegro_error);
        keep();
        return TRUE;
    }
    fprintf(out, "\n[%s] %s, driver \"%s\", %dx%d in video memory\n%-24s%11s %-10s%9s%8s%8s\n", modes[m].name, modes[m].kind,
            gfx_driver->ascii_name, VIRTUAL_W, VIRTUAL_H, "", "rate", "", "Mpixel/s", "weight", "score");
    for (i = 0; i < TESTS && go_on; i++) {
        const struct test *t = &tests[i];
        if ((t->only_bits && t->only_bits != bits) || t->pages > pages)
            continue;
        prepare(t, m, i);
        rate = measure(t);
        if (step)
            go_on = getch() != 27;
        show_from(0);
        if (bits == 8)
            set_palette_range(colours, 0, 255, FALSE);
        rates[i][m] = rate * t->units;
        scores[i][m] = against(t->name, m, rates[i][m]);
        if (scores[i][m] > 0) {
            sum += t->weight * log(scores[i][m]);
            weights += t->weight;
        }
        pixels = t->pixels == FRAME ? W * H : t->pixels;
        fprintf(out, "%-24s%11s %-10s%9s%8d%8s\n", t->name, number(rates[i][m]), t->unit,
                pixels > 1 ? number(rate * pixels / 1e6) : "-", t->weight, points(scores[i][m]));
        keep();
        go_on = go_on && !stopped();
    }
    if (go_on && weights > 0)
        mode_score[m] = exp(sum / weights);
    fprintf(out, "%-24s%48s\n", go_on ? "Score" : "Stopped", points(mode_score[m]));
    keep();
    end_mode();
    return go_on;
}

/* All numbers on one screen, 80 x 40 characters. */
static void show_table(void)
{
    int i, m, y = 30, right[MODES] = {328, 464, 600};
    bits = 8;
    set_color_depth(8);
    if (!set_svga(640, 480))
        return;
    set_palette_range(colours, 0, 255, FALSE);
    clear_to_color(screen, 0);
    rectfill(screen, 0, 0, 639, 23, colour(40, 40, 130));
    textout_ex(screen, font, "GFXBENCH " VERSION, 8, 8, 0xFF, -1);
    for (m = 0; m < MODES; m++)
        textout_right_ex(screen, font, modes[m].name, right[m], 8, 0xFC, -1);
    for (i = 0; i < TESTS; i++, y += 13) {
        if (i & 1)
            rectfill(screen, 0, y - 3, 639, y + 9, 0x24);
        textout_ex(screen, font, tests[i].name, 8, y, 0xFF, -1);
        for (m = 0; m < MODES; m++) {
            textout_right_ex(screen, font, number(rates[i][m]), right[m] - 48, y, 0xDB, -1);
            textout_right_ex(screen, font, points(scores[i][m]), right[m], y, 0xFC, -1);
        }
    }
    y += 3;
    rectfill(screen, 0, y - 5, 639, 479, colour(40, 40, 130));
    textprintf_ex(screen, font, 8, y, 0xFF, -1, "Score %28s%17s%17s", points(mode_score[0]), points(mode_score[1]), points(mode_score[2]));
    textprintf_ex(screen, font, 8, y + 15, 0xFC, -1, "TOTAL %s", points(total));
    textout_right_ex(screen, font, "rate a second, score; any key", 631, y + 15, 0xFF, -1);
    getch();
}

int main(int argc, char **argv)
{
    int i, m, chosen = 0, go_on = TRUE;
    double sum = 0, weights = 0;
    time_t now = time(NULL);
    for (i = 1; i < argc; i++) {
        if (argv[i][0] >= '1' && argv[i][0] <= '0' + MODES && !argv[i][1])
            chosen |= 1 << (argv[i][0] - '1');
        else if (!stricmp(argv[i], "/step"))
            step = TRUE;
        else if (!stricmp(argv[i], "/banked"))
            banked = TRUE;
        else {
            puts("GFXBENCH [1] [2] [3] [/step] [/banked]\n1: 320x240x8  2: 640x480x8  3: 640x480x16\n"
                 "/step: a key after each test  /banked: SVGA through the window at A0000h");
            return 1;
        }
    }
    if (!chosen)
        chosen = (1 << MODES) - 1;
    if (allegro_init() != 0 || !(out = fopen("GFXBENCH.LOG", "wt"))) {
        puts("No Allegro, or no place for GFXBENCH.LOG");
        return 1;
    }
    fprintf(out, "GFXBENCH %s, %s, GCC %s, %s", VERSION, allegro_id, __VERSION__, ctime(&now));
    make_palette();
    for (m = 0; m < MODES && go_on; m++)
        if (chosen >> m & 1)
            go_on = run_mode(m);
    for (m = 0; m < MODES; m++)
        if (mode_score[m] > 0) {
            sum += modes[m].weight * log(mode_score[m]);
            weights += modes[m].weight;
        }
    if (weights == 100)                                  /* all modes, or no total */
        total = exp(sum / weights);
    fprintf(out, "\n%-24s%48s\n100 is %s\n", "TOTAL", points(total), REFERENCE);
    fclose(out);
    if (go_on)
        show_table();
    allegro_exit();
    printf("GFXBENCH %s\n\n", VERSION);
    for (m = 0; m < MODES; m++)
        printf("  %-12s%10s   (weight %d %%)\n", modes[m].name, points(mode_score[m]), modes[m].weight);
    printf("  %-12s%10s\n\n%s100 is %s. Every test: GFXBENCH.LOG\n", "TOTAL", points(total),
           go_on ? "" : "Stopped. ", REFERENCE);
    return go_on ? 0 : 1;
}
END_OF_MAIN()
