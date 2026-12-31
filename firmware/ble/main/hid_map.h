// The report map of a HID device, and what its reports say. No ESP-IDF in here: test/ runs it on the computer.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { HID_KEYBOARD = 1, HID_MOUSE = 2, HID_PAD = 4 };          // the bits of the sign of life
enum { HID_INPUT = 1, HID_OUTPUT = 2 };                         // report types, as in the Report Reference descriptor

// the gamepad's buttons, as open486's usb_ports.v has them
enum { PAD_LEFT = 1 << 11, PAD_RIGHT = 1 << 10, PAD_UP = 1 << 9, PAD_DOWN = 1 << 8, PAD_A = 1 << 7, PAD_B = 1 << 6, PAD_X = 1 << 5,
       PAD_Y = 1 << 4, PAD_L = 1 << 3, PAD_R = 1 << 2, PAD_SELECT = 1 << 1, PAD_START = 1 };

#define HID_FIELDS 64
#define HID_KEYS   10                                           // of one report

typedef struct {
    uint16_t report;                                            // service << 8 | report ID
    uint8_t  type;                                              // HID_INPUT, HID_OUTPUT
    uint8_t  kind;                                              // HID_KEYBOARD...
    bool     array;
    uint8_t  size;                                              // bits
    uint16_t count, bit;
    uint16_t page, usage;                                       // of the first element; the others follow
    int32_t  min, max;
} hid_field_t;

typedef struct {
    uint8_t     kinds;
    uint8_t     n;
    uint8_t     pad_buttons;
    bool        right_is_rx;                                    // the right stick is Rx, Ry instead of Z, Rz
    hid_field_t f[HID_FIELDS];
} hid_map_t;

typedef struct {
    struct { bool used; uint16_t report; uint8_t mods, n, key[HID_KEYS]; } kb[4];     // a keyboard may have more than one kind of report
    uint8_t  mods, n, key[HID_KEYS];                            // all of them together
    uint8_t  buttons;                                           // of the mouse
    int32_t  dx, dy;                                            // of this report
    uint16_t pad;
    uint8_t  axis[4];                                           // X, Y, right X, right Y; 128 is the middle
} hid_state_t;

void hid_state_clear(hid_state_t *s);
// Adds the fields of a report map to m (cleared by the caller before the first one)
void hid_map_parse(hid_map_t *m, uint8_t service, const uint8_t *map, size_t len);
bool hid_map_uses(const hid_map_t *m, uint16_t report, uint8_t type);
// The kinds of device that this input report has something to say about; 0: none
int  hid_report(const hid_map_t *m, hid_state_t *s, uint16_t report, const uint8_t *data, size_t len);
// An output report with the keyboard's lights (bit 0 Num, 1 Caps, 2 Scroll Lock): its length, 0: this report has none
size_t hid_lights(const hid_map_t *m, uint16_t report, uint8_t lights, uint8_t *data, size_t room);
// The four keys to send: those that were sent and are still held first, then new ones
void hid_four_keys(uint8_t sent[4], const uint8_t *held, int n);
