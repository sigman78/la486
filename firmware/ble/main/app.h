#pragma once
#include "hid_map.h"
#include "pad.h"
#include "esp_timer.h"
#include "host/ble_hs.h"

enum { DEVICES = 8, NAME = 32 };
typedef enum { FROM_NOBODY, FROM_FPGA, FROM_USB } port_t;       // who gave a command and gets the answer

// What the main task is told. Everything but the reports is done there, one thing after the other.
typedef struct {
    enum { EV_COMMAND, EV_SEEN, EV_CONNECTED, EV_ENCRYPTED, EV_GONE, EV_CODE, EV_LIGHTS, EV_SET_UP } what;
    int      status;                                            // NimBLE's code; EV_SEEN: device; EV_CODE: the code; EV_LIGHTS: the lights
    int      device;                                            // EV_CONNECTED, EV_GONE, EV_SET_UP
    uint16_t conn;
    port_t   from;
    char     text[80];
} event_t;
void tell(const event_t *e);

// ---- line.c: the serial line to the FPGA, and the USB port
void line_start(void);
void say(port_t to, const char *format, ...) __attribute__((format(printf, 2, 3)));      // one line of text
void say_if_room(port_t to, const char *format, ...) __attribute__((format(printf, 2, 3)));      // never waits: for the reports, whose watcher may have gone
void say_wait(port_t to);                                       // 00h: still at work
void send_alive(uint8_t kinds);
void send_keyboard(uint8_t mods, const uint8_t key[4]);
void send_mouse(uint8_t buttons, int dx, int dy);
void send_pad(uint16_t buttons, const uint8_t axis[4]);

// ---- radio.c: Bluetooth
typedef struct {
    // kept in the flash
    bool       paired;
    ble_addr_t addr;
    uint8_t    kinds;
    char       name[NAME];
    // since the start
    bool       known;                                           // map and handles are there from an earlier connection
    volatile bool ready;
    bool       refused;                                         // has forgotten us
    bool       asks;                                            // starts the encryption itself when it comes back
    uint16_t   conn;
    int8_t     battery;                                         // -1: unknown
    int64_t    not_before;                                      // no new attempt until then
    hid_map_t  map;
    hid_state_t state;
    struct { uint16_t handle, ccc, report; } in[12];
    struct { uint16_t handle, report; bool quiet; } out;        // the lights
    int        ins;
} device_t;
extern device_t dev[DEVICES];

typedef struct {
    ble_addr_t addr;
    char       name[NAME];
    uint16_t   appearance;
    bool       hid, open;                                       // open: in pairing mode
    int8_t     rssi;
    uint8_t    event, flags;                                    // the kind of advertisement and its flags, for the log
    int64_t    since;                                           // ms
    bool       shown;                                           // for main.c
    int64_t    last;                                            // heard, ms
    int64_t    skip_until;                                      // for main.c: failed, not again before this time
} found_t;
enum { FOUND = 26 };
extern found_t found[FOUND];
extern int founds;
extern volatile int heard;                                      // different addresses since it was set to 0, at most 64

static inline int64_t now(void) { return esp_timer_get_time() / 1000; }      // ms
bool same_addr(const ble_addr_t *a, const ble_addr_t *b);
void radio_start(void);
typedef enum { QUIET, FOR_KNOWN, FOR_NEW } listen_t;            // FOR_NEW asks for names, too
void radio_listen(listen_t how);
bool radio_connect(int i, const ble_addr_t *addr, int ms, int attempt);      // EV_CONNECTED follows
int  radio_setup(int i);                                        // find the reports, switch them on; blocks for a second or so
void radio_lights(uint8_t lights);
void radio_refresh(void);                                       // sign of life, with the state of keyboard and gamepad
uint8_t radio_kinds(uint16_t appearance);
extern volatile port_t watcher;                                 // gets every report as text
bool radio_pad_keys(void);                                      // the gamepad is keys now, and no joystick
void radio_set_pad_keys(bool keys);
extern volatile int mouse_speed;                                // 1 to 7, 4: as it comes
