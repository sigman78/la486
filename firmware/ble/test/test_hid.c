// The report maps of typical devices and what their reports mean. test/run.sh
#include "../main/hid_map.h"
#include <stdio.h>
#include <string.h>
static int bad;
#define CHECK(x) do { if (!(x)) { printf("%s:%d: %s\n", __FILE__, __LINE__, #x); bad++; } } while (0)
#define MAP(m, a) do { memset(&m, 0, sizeof m); hid_map_parse(&m, 0, a, sizeof a); } while (0)
#define SEND(id, ...) hid_report(&m, &s, id, (const uint8_t[]){__VA_ARGS__}, sizeof((const uint8_t[]){__VA_ARGS__}))

// six keys and lights in report 1, media keys in 2, every key a bit in 3
static const uint8_t keyboard[] = {
    0x05,1, 0x09,6, 0xA1,1, 0x85,1, 0x05,7, 0x19,0xE0, 0x29,0xE7, 0x15,0, 0x25,1, 0x75,1, 0x95,8, 0x81,2, 0x95,1, 0x75,8, 0x81,1,
    0x95,5, 0x75,1, 0x05,8, 0x19,1, 0x29,5, 0x91,2, 0x95,1, 0x75,3, 0x91,1, 0x95,6, 0x75,8, 0x15,0, 0x26,0xFF,0, 0x05,7, 0x19,0, 0x29,0xFF, 0x81,0, 0xC0,
    0x05,0x0C, 0x09,1, 0xA1,1, 0x85,2, 0x19,0, 0x2A,0x3C,2, 0x15,0, 0x26,0x3C,2, 0x95,1, 0x75,16, 0x81,0, 0xC0,
    0x05,1, 0x09,6, 0xA1,1, 0x85,3, 0x05,7, 0x19,0xE0, 0x29,0xE7, 0x15,0, 0x25,1, 0x75,1, 0x95,8, 0x81,2, 0x19,0, 0x29,0x77, 0x95,120, 0x81,2, 0xC0};
// 16 buttons, 12 bits of X and Y, wheels
static const uint8_t mouse[] = {
    0x05,1, 0x09,2, 0xA1,1, 0x85,2, 0x09,1, 0xA1,0, 0x05,9, 0x19,1, 0x29,16, 0x15,0, 0x25,1, 0x95,16, 0x75,1, 0x81,2,
    0x05,1, 0x16,1,0xF8, 0x26,0xFF,7, 0x75,12, 0x95,2, 0x09,0x30, 0x09,0x31, 0x81,6, 0x15,0x81, 0x25,0x7F, 0x75,8, 0x95,1, 0x09,0x38, 0x81,6,
    0x95,1, 0x05,0x0C, 0x0A,0x38,2, 0x81,6, 0xC0, 0xC0};
// two sticks of 16 bits, two triggers of 10, a cross that starts at 1, 15 buttons
static const uint8_t pad[] = {
    0x05,1, 0x09,5, 0xA1,1, 0x85,1, 0x09,1, 0xA1,0, 0x09,0x30, 0x09,0x31, 0x15,0, 0x27,0xFF,0xFF,0,0, 0x95,2, 0x75,16, 0x81,2, 0xC0,
    0x09,1, 0xA1,0, 0x09,0x32, 0x09,0x35, 0x15,0, 0x27,0xFF,0xFF,0,0, 0x95,2, 0x75,16, 0x81,2, 0xC0,
    0x05,2, 0x09,0xC5, 0x15,0, 0x26,0xFF,3, 0x95,1, 0x75,10, 0x81,2, 0x15,0, 0x25,0, 0x75,6, 0x95,1, 0x81,3,
    0x05,2, 0x09,0xC4, 0x15,0, 0x26,0xFF,3, 0x95,1, 0x75,10, 0x81,2, 0x15,0, 0x25,0, 0x75,6, 0x95,1, 0x81,3,
    0x05,1, 0x09,0x39, 0x15,1, 0x25,8, 0x35,0, 0x46,0x3B,1, 0x66,0x14,0, 0x75,4, 0x95,1, 0x81,0x42, 0x75,4, 0x95,1, 0x15,0, 0x25,0, 0x35,0, 0x45,0, 0x65,0, 0x81,3,
    0x05,9, 0x19,1, 0x29,15, 0x15,0, 0x25,1, 0x75,1, 0x95,15, 0x81,2, 0x15,0, 0x25,0, 0x75,1, 0x95,1, 0x81,3, 0xC0};
// the simple kind: 8 bits, 10 buttons, the right stick is Rx and Ry
static const uint8_t pad10[] = {
    0x05,1, 0x09,4, 0xA1,1, 0x15,0x81, 0x25,0x7F, 0x75,8, 0x95,4, 0x09,0x30, 0x09,0x31, 0x09,0x33, 0x09,0x34, 0x81,2,
    0x05,9, 0x19,1, 0x29,10, 0x15,0, 0x25,1, 0x75,1, 0x95,10, 0x81,2, 0x75,6, 0x95,1, 0x81,3, 0xC0};

int main(void)
{
    hid_map_t m; hid_state_t s; uint8_t out[4];

    MAP(m, keyboard); hid_state_clear(&s);
    CHECK(m.kinds == HID_KEYBOARD);
    CHECK(hid_map_uses(&m, 1, HID_INPUT) && hid_map_uses(&m, 3, HID_INPUT) && !hid_map_uses(&m, 2, HID_INPUT));
    CHECK(SEND(1, 2, 0, 4, 5, 0, 0, 0, 0) == HID_KEYBOARD && s.mods == 2 && s.n == 2 && s.key[0] == 4 && s.key[1] == 5);
    CHECK(SEND(2, 0xE9, 0) == 0);
    CHECK(SEND(3, 1, 0x40, 0) == HID_KEYBOARD && s.mods == 3 && s.n == 3 && s.key[2] == 6);     // both reports together
    CHECK(SEND(1, 0, 0, 1, 1, 1, 1, 1, 1) == 0 && s.n == 3);                                    // too many: nothing changes
    CHECK(SEND(1, 0, 0, 0, 0, 0, 0, 0, 0) == HID_KEYBOARD && s.mods == 1 && s.n == 1);
    CHECK(SEND(3, 0, 0, 0) == HID_KEYBOARD && !s.mods && !s.n);
    CHECK(hid_lights(&m, 1, 2, out, 4) == 1 && out[0] == 2 && hid_lights(&m, 3, 2, out, 4) == 0);

    MAP(m, mouse); hid_state_clear(&s);
    CHECK(m.kinds == HID_MOUSE);
    CHECK(SEND(2, 1, 0, 0xFF, 0x5F, 0, 0, 0) == HID_MOUSE && s.buttons == 1 && s.dx == -1 && s.dy == 5);
    CHECK(SEND(2, 6, 0, 0x01, 0x08, 0x80, 0, 0) == HID_MOUSE && s.buttons == 6 && s.dx == -2047 && s.dy == -2048);
    CHECK(SEND(2, 8, 0, 0, 0, 0, 1, 0) == HID_MOUSE && !s.buttons && !s.dx && !s.dy);

    MAP(m, pad); hid_state_clear(&s);
    CHECK(m.kinds == HID_PAD && m.pad_buttons == 15 && !m.right_is_rx);
    CHECK(SEND(1, 0,0x80, 0,0, 0xFF,0xFF, 0,0x80, 0,0, 0,0, 3, 0x01,0x08) == HID_PAD);
    CHECK(s.axis[0] == 127 && s.axis[1] == 0 && s.axis[2] == 255 && s.pad == (PAD_RIGHT | PAD_A | PAD_START));
    CHECK(SEND(1, 0,0x80, 0,0x80, 0,0x80, 0,0x80, 0,0, 0,0, 0, 0x18,0x04) == HID_PAD && s.pad == (PAD_X | PAD_Y | PAD_SELECT));

    MAP(m, pad10); hid_state_clear(&s);
    CHECK(m.kinds == HID_PAD && m.right_is_rx);
    CHECK(SEND(0, 0x81, 0x7F, 0, 0x7F, 0x84, 0) == HID_PAD && s.axis[0] == 0 && s.axis[1] == 255 && s.axis[2] == 127 && s.axis[3] == 255);
    CHECK(s.pad == (PAD_X | PAD_START));

    uint8_t sent[4] = {0};
    hid_four_keys(sent, (uint8_t[]){4, 5, 6, 7, 8}, 5); CHECK(!memcmp(sent, "\4\5\6\7", 4));
    hid_four_keys(sent, (uint8_t[]){8, 7, 5, 4}, 4);    CHECK(!memcmp(sent, "\4\5\7\10", 4));
    hid_four_keys(sent, sent, 0);                       CHECK(!memcmp(sent, "\0\0\0\0", 4));

    unsigned r = 1;                                             // rubbish must do no harm
    for (int i = 0; i < 200000; i++) {
        uint8_t junk[64], rep[16];
        for (int k = 0; k < 64; k++) junk[k] = (r = r * 1103515245 + 12345) >> 16;
        for (int k = 0; k < 16; k++) rep[k] = (r = r * 1103515245 + 12345) >> 16;
        if (i & 1) { memcpy(junk, i & 2 ? mouse : keyboard, 60); junk[r % 60] ^= 1 << (r >> 8 & 7); }
        memset(&m, 0, sizeof m); hid_map_parse(&m, 1, junk, r % 65); hid_state_clear(&s);
        for (int k = 0; k < m.n; k++) hid_report(&m, &s, m.f[k].report, rep, r % 17), hid_lights(&m, m.f[k].report, 7, out, 4);
    }
    printf(bad ? "FAILED: %d\n" : "report maps: passed\n", bad);
    return bad != 0;
}
