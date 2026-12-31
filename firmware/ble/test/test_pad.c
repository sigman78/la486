// What a gamepad's buttons and stick become for the PC. test/run.sh
#include "../main/pad.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int bad;
#define CHECK(x) do { if (!(x)) { printf("%s:%d: %s\n", __FILE__, __LINE__, #x); bad++; } } while (0)

static pad_t p;
static int64_t ms = 1000;
static void now_at(uint16_t buttons, int x, int y) { pad_update(&p, buttons, (uint8_t[]){x, y, 128, 128}, ms); }
static void press(uint16_t buttons) { now_at(buttons, 128, 127); }
static bool holds(uint8_t mods, const char *keys)
{
    bool all = p.mods == mods && p.n == strlen(keys);
    for (int i = 0; all && i < p.n; i++) all = memchr(keys, p.key[i], p.n);
    return all;
}
static bool stick(int x, int y) { return p.xy[0] == x && p.xy[1] == y; }

int main(void)
{
    pad_clear(&p);
    press(0); CHECK(!p.keys && !p.buttons && stick(128, 128) && holds(0, ""));

    // a joystick: buttons, the cross to its ends, the keys that every game needs
    press(PAD_A | PAD_X); CHECK(p.buttons == (PAD_A | PAD_X) && holds(0, ""));
    press(PAD_B | PAD_Y); CHECK(p.buttons == (PAD_B | PAD_Y) && holds(0, ""));
    press(PAD_LEFT | PAD_DOWN); CHECK(stick(0, 255) && !p.buttons && holds(0, ""));
    press(PAD_RIGHT | PAD_UP); CHECK(stick(255, 0));
    now_at(PAD_LEFT, 255, 0); CHECK(p.xy[0] == 0);              // the cross goes first
    press(PAD_START); CHECK(holds(0, "\x28")); press(0); CHECK(holds(0, ""));
    press(PAD_L | PAD_R); CHECK(holds(0, "\x4B\x4E")); press(0);

    // the stick: still in the middle, both ends, the corners of the circle are the corners of the square, no jumps on the way
    now_at(0, 135, 121); CHECK(stick(128, 128));
    now_at(0, 0, 128); CHECK(stick(0, 128)); now_at(0, 255, 128); CHECK(stick(255, 128));
    now_at(0, 128, 0); CHECK(stick(128, 0)); now_at(0, 128, 255); CHECK(stick(128, 255));
    now_at(0, 128 - 90, 128 - 90); CHECK(stick(0, 0)); now_at(0, 128 + 90, 128 + 90); CHECK(stick(255, 255));
    now_at(0, 0, 0); CHECK(stick(0, 0)); now_at(0, 255, 255); CHECK(stick(255, 255)); now_at(0, 255, 0); CHECK(stick(255, 0));
    for (int x = 0, last = -1; x < 256; last = p.xy[0], x++) { now_at(0, x, 128); CHECK(p.xy[0] >= last && p.xy[0] - last < 4 + (x == 0) && p.xy[1] == 128); }
    for (int x = 1; x < 256; x++)
        for (int y = 1; y < 256; y++) { now_at(0, x, y); int l = p.xy[0], t = p.xy[1]; now_at(0, 256 - x, 256 - y); CHECK(abs(l + p.xy[0] - 256) < 2 && abs(t + p.xy[1] - 256) < 2); }

    // Select is Esc, for a while, when it is let go
    press(PAD_SELECT); CHECK(holds(0, "")); ms += 500; press(PAD_SELECT); CHECK(holds(0, ""));
    press(0); CHECK(holds(0, "\x29")); ms += 59; press(0); CHECK(holds(0, "\x29")); ms += 1; press(0); CHECK(holds(0, ""));

    // Start with Select held: keys from now on; neither Enter nor Esc comes of it, in whatever order they are let go
    press(PAD_SELECT); press(PAD_SELECT | PAD_START); CHECK(p.keys && holds(0, "")); press(PAD_SELECT); CHECK(holds(0, "")); press(0); CHECK(holds(0, ""));
    press(PAD_A); CHECK(holds(1, "")); press(PAD_B); CHECK(holds(4, "")); press(PAD_X); CHECK(holds(0, "\x2C")); press(PAD_Y); CHECK(holds(2, ""));
    press(PAD_LEFT | PAD_UP | PAD_A | PAD_X); CHECK(holds(1, "\x50\x52\x2C")); press(PAD_RIGHT | PAD_DOWN | PAD_L); CHECK(holds(0, "\x4F\x51\x4B"));
    press(PAD_START); CHECK(holds(0, "\x28")); press(PAD_SELECT); press(0); CHECK(holds(0, "\x29")); ms += 100; press(0); CHECK(holds(0, ""));

    // the stick as arrows: does not flicker at its threshold; the cross goes first
    now_at(0, 60, 128); CHECK(holds(0, "\x50")); now_at(0, 75, 128); CHECK(holds(0, "\x50")); now_at(0, 85, 128); CHECK(holds(0, "")); now_at(0, 75, 128); CHECK(holds(0, ""));
    now_at(0, 200, 200); CHECK(holds(0, "\x4F\x51")); now_at(PAD_UP, 200, 200); CHECK(holds(0, "\x52")); now_at(0, 0, 255); CHECK(holds(0, "\x50\x51"));

    // it goes with things held: nothing stays, but it is still keys
    press(PAD_A | PAD_X | PAD_LEFT | PAD_SELECT); pad_clear(&p); CHECK(p.keys && holds(0, "") && stick(128, 128) && !p.buttons); press(0); CHECK(holds(0, ""));
    // and back to a joystick, a direction held all the time
    press(PAD_UP); CHECK(holds(0, "\x52")); press(PAD_UP | PAD_SELECT); press(PAD_UP | PAD_SELECT | PAD_START); CHECK(!p.keys && holds(0, "") && stick(128, 0));
    press(PAD_UP | PAD_START); CHECK(holds(0, "")); press(PAD_UP); CHECK(holds(0, "")); press(0); CHECK(holds(0, ""));

    printf("what a gamepad becomes: %s\n", bad ? "FAILED" : "passed");
    return bad != 0;
}
