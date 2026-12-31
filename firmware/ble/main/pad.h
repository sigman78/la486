// What a gamepad is for the PC: a joystick, or keys. No ESP-IDF in here: test/ runs it on the computer.
//
//             joystick                         keys
//   cross     the joystick                     arrows
//   stick     the joystick                     arrows
//   A B X Y   buttons 1 to 4                   Ctrl, Alt, Space, Shift
//   L R       Page Up, Page Down               the same
//   Start     Enter                            the same
//   Select    Esc, when it is let go           the same
//
// Start with Select held changes from one to the other, until the next start; the command PAD for good.
#pragma once
#include "hid_map.h"

typedef struct {
    // for the PC
    bool     keys;                                              // it is keys now, and no joystick
    uint16_t buttons;                                           // of the joystick: PAD_A, PAD_B, PAD_X, PAD_Y
    uint8_t  xy[2];                                             // 0 left, up; 128 the middle; 255 right, down
    uint8_t  mods, n, key[8];                                   // as a keyboard's
    // between two calls
    uint16_t cross;                                             // where the stick points, as the cross would
    bool     select, start, used, enter;                        // used: Select was a shift. enter: Start is Enter
    int64_t  esc;                                               // Esc is held until then, ms
} pad_t;

void pad_clear(pad_t *p);                                       // it has gone; joystick or keys stays
// The state of the gamepad, on every report and ten times a second: ms is the time
void pad_update(pad_t *p, uint16_t buttons, const uint8_t axis[4], int64_t ms);
