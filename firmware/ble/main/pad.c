#include "pad.h"
#include <string.h>

enum { REST = 10, FULL = 118 };                                 // of 127: no movement below, the end of the way from there on
enum { POINTS = 64, NO_MORE = 48 };                             // the stick as a cross
enum { ESC_MS = 60 };                                           // longer than one tick of a DOS program's clock
enum { CROSS = PAD_LEFT | PAD_RIGHT | PAD_UP | PAD_DOWN };

static const struct { uint16_t button; uint8_t mod, key; bool always; } keys[] = {
    {PAD_L, 0, 0x4B, true}, {PAD_R, 0, 0x4E, true},
    {PAD_LEFT, 0, 0x50, false}, {PAD_RIGHT, 0, 0x4F, false}, {PAD_UP, 0, 0x52, false}, {PAD_DOWN, 0, 0x51, false},
    {PAD_A, 1, 0, false}, {PAD_B, 4, 0, false}, {PAD_X, 0, 0x2C, false}, {PAD_Y, 2, 0, false},
};
enum { ENTER = 0x28, ESC = 0x29 };

static int magnitude(int v) { return v < 0 ? -v : v; }

static int root(int v)
{
    int r = 0;
    while ((r + 1) * (r + 1) <= v) r++;
    return r;
}

// A stick moves in a circle, a joystick of the time in a square: its corners are the ends of both axes, and that is where games
// ask for it when they calibrate. So the circle is stretched to the square.
static void square(const uint8_t axis[2], uint8_t xy[2])
{
    int x = axis[0] - 128, y = axis[1] - 128;
    int far = root(x * x + y * y), most = magnitude(x) > magnitude(y) ? magnitude(x) : magnitude(y);
    if (far <= REST) { xy[0] = xy[1] = 128; return; }
    int to = far >= FULL ? 128 : (far - REST) * 128 / (FULL - REST);
    x = x * to / most; y = y * to / most;
    xy[0] = x > 127 ? 255 : 128 + x;
    xy[1] = y > 127 ? 255 : 128 + y;
}

static uint16_t points(uint16_t was, int v, uint16_t low, uint16_t high)
{
    if (v < (was & low ? -NO_MORE : -POINTS)) return low;
    if (v > (was & high ? NO_MORE : POINTS)) return high;
    return 0;
}

void pad_clear(pad_t *p)
{
    bool k = p->keys;
    memset(p, 0, sizeof *p);
    p->keys = k;
    p->xy[0] = p->xy[1] = 128;
}

void pad_update(pad_t *p, uint16_t b, const uint8_t axis[4], int64_t ms)
{
    bool select = b & PAD_SELECT, start = b & PAD_START;
    if (start && !p->start) {
        if (select) { p->keys = !p->keys; p->used = true; }
        else p->enter = true;
    }
    if (!start) p->enter = false;
    if (!select && p->select) {
        if (!p->used) p->esc = ms + ESC_MS;
        p->used = false;
    }
    p->select = select; p->start = start;

    p->cross = points(p->cross, axis[0] - 128, PAD_LEFT, PAD_RIGHT) | points(p->cross, axis[1] - 128, PAD_UP, PAD_DOWN);
    square(axis, p->xy);
    if (b & PAD_LEFT) p->xy[0] = 0;
    if (b & PAD_RIGHT) p->xy[0] = 255;
    if (b & PAD_UP) p->xy[1] = 0;
    if (b & PAD_DOWN) p->xy[1] = 255;
    p->buttons = b & (PAD_A | PAD_B | PAD_X | PAD_Y);

    if (!(b & CROSS)) b |= p->cross;
    p->mods = p->n = 0;
    if (p->enter) p->key[p->n++] = ENTER;
    if (ms < p->esc) p->key[p->n++] = ESC;
    for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) {
        if (!(b & keys[i].button) || !(p->keys || keys[i].always)) continue;
        p->mods |= keys[i].mod;
        if (keys[i].key && p->n < sizeof p->key) p->key[p->n++] = keys[i].key;
    }
}
