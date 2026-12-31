// The Bluetooth receiver of la486: docs/bluetooth.md. Commands, pairing, and who is connected when.
#include "app.h"
#include "driver/gpio.h"
#include "esp_app_desc.h"
#include "esp_log.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/task.h"
#include "nvs.h"
#include "nvs_flash.h"
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

static const char *TAG = "main";
enum { BUTTON = GPIO_NUM_9, NEAR = -60 };

static QueueHandle_t events;
static nvs_handle_t flash;

static struct {
    enum { IDLE, SCAN, PAIR, WATCH } what;
    port_t  from;
    uint8_t kinds;                                              // PAIR: of these kinds, 0: any
    int     target;                                             // PAIR: this one of found[], -1: the best
    int64_t end, beat, first;
} job;
static struct {
    int     device;                                             // -1: no connection is being made
    bool    fresh;                                              // for the first time
    port_t  from;
    bool    encrypted;
    int     tries;                                              // each with other timing
    int64_t end;
    int64_t secure_at;                                          // when to start the encryption, 0: not now
} linking = {.device = -1};
static volatile bool setting_up;                                // in its own task: a device may take its time, commands are answered all the same
static TaskHandle_t setup_task;
static uint8_t lights;                                          // the keyboard's, as the FPGA wants them
static char wants_code[NAME];                                   // a keyboard that could not be paired without showing a code

void tell(const event_t *e) { xQueueSend(events, e, pdMS_TO_TICKS(100)); }

static const char *kind_name(uint8_t k)
{
    return k & HID_KEYBOARD ? "keyboard" : k & HID_MOUSE ? "mouse" : k & HID_PAD ? "gamepad" : "unknown";
}

// ---- kept in the flash ---------------------------------------------------------------------------------------------
typedef struct { uint8_t paired, type, addr[6], kinds; char name[NAME]; } saved_t;

static void save(void)
{
    saved_t s[DEVICES] = {0};
    for (int i = 0; i < DEVICES; i++) {
        if (!dev[i].paired) continue;
        s[i].paired = 1; s[i].type = dev[i].addr.type; s[i].kinds = dev[i].kinds;
        memcpy(s[i].addr, dev[i].addr.val, 6);
        memcpy(s[i].name, dev[i].name, NAME);
    }
    if (nvs_set_blob(flash, "devices", s, sizeof s) || nvs_commit(flash)) ESP_LOGE(TAG, "the devices were not saved");
}

static void load(void)
{
    saved_t s[DEVICES];
    size_t n = sizeof s;
    uint8_t speed;
    if (!nvs_get_u8(flash, "speed", &speed) && speed >= 1 && speed <= 7) mouse_speed = speed;
    uint8_t keys;
    if (!nvs_get_u8(flash, "padkeys", &keys)) radio_set_pad_keys(keys == 1);
    if (nvs_get_blob(flash, "devices", s, &n) || n != sizeof s) return;
    for (int i = 0; i < DEVICES; i++) {
        if (!s[i].paired) continue;
        dev[i].paired = true; dev[i].addr.type = s[i].type; dev[i].kinds = s[i].kinds;
        memcpy(dev[i].addr.val, s[i].addr, 6);
        memcpy(dev[i].name, s[i].name, NAME);
        dev[i].name[NAME - 1] = 0;
        dev[i].asks = dev[i].kinds & HID_PAD;
    }
}

// ---- answers -------------------------------------------------------------------------------------------------------
static void good(port_t to) { if (to) say(to, "."); }
static void job_ends(const char *why)                           // NULL: well
{
    port_t to = job.from;
    if (job.what == WATCH) watcher = FROM_NOBODY;
    job.what = IDLE; job.from = FROM_NOBODY;
    if (to && why) say(to, "!%s", why);
    else good(to);
}

static bool no_keyboard(void)
{
    for (int i = 0; i < DEVICES; i++)
        if (dev[i].paired && dev[i].kinds & HID_KEYBOARD) return false;
    return true;
}

static void listen(void)
{
    int away = 0, here = 0;
    if (linking.device >= 0 || setting_up) return;
    for (int i = 0; i < DEVICES; i++) {
        here += dev[i].conn != BLE_HS_CONN_HANDLE_NONE;
        away += dev[i].paired && dev[i].conn == BLE_HS_CONN_HANDLE_NONE;
    }
    if (here >= CONFIG_BT_NIMBLE_MAX_CONNECTIONS && job.what != SCAN) radio_listen(QUIET);
    else radio_listen(job.what == SCAN || job.what == PAIR || no_keyboard() ? FOR_NEW : away ? FOR_KNOWN : QUIET);
}

// ---- connections ---------------------------------------------------------------------------------------------------
static void link_fails(const char *why)
{
    int i = linking.device;
    if (i < 0) return;
    bool fresh = linking.fresh;
    ESP_LOGW(TAG, "device %d: %s", i + 1, why);
    linking.device = -1; linking.secure_at = 0;
    dev[i].not_before = now() + 5000;
    if (dev[i].conn != BLE_HS_CONN_HANDLE_NONE) ble_gap_terminate(dev[i].conn, BLE_ERR_REM_USER_CONN_TERM);
    else if (ble_gap_conn_active()) ble_gap_conn_cancel();
    if (fresh) {
        if (dev[i].addr.type || memcmp(dev[i].addr.val, "\0\0\0\0\0", 6)) ble_store_util_delete_peer(&dev[i].addr);
        for (int f = 0; f < founds; f++)
            if (same_addr(&found[f].addr, &dev[i].addr)) found[f].skip_until = now() + 10000;
        dev[i].paired = false;
        if (job.what == PAIR) job_ends(why);
    }
}

static bool try_again(void)
{
    if (linking.encrypted || linking.tries >= 9 || now() > linking.end - 1000) return false;
    linking.tries++; linking.secure_at = 0;
    return radio_connect(linking.device, &dev[linking.device].addr, 4000, linking.tries);
}

static void pair(int f)
{
    int i = 0;
    while (i < DEVICES && !(dev[i].paired && same_addr(&dev[i].addr, &found[f].addr))) i++;
    if (i == DEVICES)
        for (i = 0; i < DEVICES && (dev[i].paired || dev[i].conn != BLE_HS_CONN_HANDLE_NONE);) i++;
    if (i == DEVICES) { job_ends("Eight devices are paired. FORGET one of them first."); return; }
    ble_store_util_delete_peer(&found[f].addr);
    dev[i].paired = dev[i].known = dev[i].refused = false;
    dev[i].addr = found[f].addr;
    dev[i].kinds = radio_kinds(found[f].appearance);
    memcpy(dev[i].name, found[f].name, NAME);
    if (job.from) say(job.from, "Found: %s, %d dBm", dev[i].name[0] ? dev[i].name : "a device without a name", found[f].rssi);
    linking.device = i; linking.fresh = true; linking.from = job.from; linking.encrypted = false; linking.tries = 0; linking.end = now() + 20000;
    ESP_LOGI(TAG, "device %d: address %02x:%02x:%02x:%02x:%02x:%02x type %d, advertisement %d, flags %x, appearance %x", i + 1,
             found[f].addr.val[5], found[f].addr.val[4], found[f].addr.val[3], found[f].addr.val[2], found[f].addr.val[1], found[f].addr.val[0],
             found[f].addr.type, found[f].event, found[f].flags, found[f].appearance);
    if (!radio_connect(i, &found[f].addr, 10000, 0)) link_fails("No connection.");
}

static void connected(const event_t *e)
{
    if (linking.device != e->device) {                          // too late, it was given up
        if (!e->status) ble_gap_terminate(e->conn, BLE_ERR_REM_USER_CONN_TERM);
        return;
    }
    if (e->status) {
        ESP_LOGW(TAG, "no connection: %x", e->status);
        if (!linking.fresh || !try_again()) link_fails("No connection.");
        return;
    }
    // A gamepad (8BitDo) asks for the encryption itself, a tenth of a second after it has come back, and NimBLE starts it then. Started from here
    // as well it was started twice: the connection broke with error 3Dh, or was deaf. So such a device gets the time to ask.
    linking.secure_at = now() + (dev[e->device].asks && !linking.fresh ? 700 : 0);
}

static void secure(void)
{
    linking.secure_at = 0;
    int rc = ble_gap_security_initiate(dev[linking.device].conn);
    if (rc && rc != BLE_HS_EALREADY) link_fails("The device refuses encryption.");
}

static void encrypted(const event_t *e)
{
    int i = linking.device;
    if (i < 0 || dev[i].conn != e->conn || linking.encrypted) return;
    if (e->status) {
        ESP_LOGW(TAG, "encryption: %x", e->status);
        dev[i].refused = !linking.fresh;
        link_fails(linking.fresh ? "Pairing failed." : "It has forgotten this receiver: pair it again.");
        if (dev[i].refused) dev[i].not_before = now() + 30000;
        return;
    }
    linking.encrypted = true; linking.secure_at = 0;
    setting_up = true;
    xTaskNotifyGive(setup_task);
    int64_t end = now() + (linking.fresh ? 20000 : 10000);
    if (linking.end < end) linking.end = end;                   // then tick() ends the connection, and with it the setup
}

static void setup(void *arg)
{
    for (;;) {
        ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
        int i = linking.device;
        int64_t t = now();
        int rc = i < 0 ? BLE_HS_ENOTCONN : radio_setup(i);
        ESP_LOGI(TAG, "device %d: set up in %d ms, %d", i + 1, (int)(now() - t), rc);
        tell(&(event_t){.what = EV_SET_UP, .status = rc, .device = i});
    }
}

static void set_up(const event_t *e)
{
    int i = linking.device, rc = e->status;
    setting_up = false;
    if (i < 0 || i != e->device) return;                        // it was given up in the meantime
    if (!rc && dev[i].conn == BLE_HS_CONN_HANDLE_NONE) rc = BLE_HS_ENOTCONN;
    if (rc) {
        dev[i].asks = !dev[i].asks;                             // the other way next time
        link_fails("The device does not answer as it should.");
        return;
    }
    if (!dev[i].known) { link_fails("It is no keyboard, mouse or gamepad."); return; }
    dev[i].kinds = dev[i].map.kinds;
    dev[i].refused = false;
    radio_lights(lights);
    struct ble_gap_conn_desc c;
    if (!ble_gap_conn_find(dev[i].conn, &c) && c.conn_itvl > 12)
        ble_gap_update_params(dev[i].conn, &(struct ble_gap_upd_params){.itvl_min = 6, .itvl_max = 12, .supervision_timeout = 300});
    if (linking.fresh && !ble_gap_conn_find(dev[i].conn, &c)) {
        dev[i].addr = c.peer_id_addr;                           // its real address, if it hides behind changing ones
        for (int k = 0; k < DEVICES; k++)
            if (k != i && dev[k].paired && same_addr(&dev[k].addr, &dev[i].addr)) dev[k].paired = false;
        dev[i].paired = true;
        dev[i].asks = dev[i].kinds & HID_PAD;
        save();
        if (linking.from) {
            if (dev[i].battery >= 0) say(linking.from, "Paired: %s, %s, battery %d %%", dev[i].name, kind_name(dev[i].kinds), dev[i].battery);
            else say(linking.from, "Paired: %s, %s", dev[i].name, kind_name(dev[i].kinds));
        }
        wants_code[0] = 0;
        linking.device = -1;
        if (job.what == PAIR) job_ends(NULL);
    }
    linking.device = -1;
}

static void code_wanted(const event_t *e)
{
    int i = linking.device;
    if (i < 0) return;
    if (!linking.from) {
        ble_addr_t a = dev[i].addr;
        memcpy(wants_code, dev[i].name, NAME);
        link_fails("It wants a code, and nobody would see it.");
        for (int f = 0; f < founds; f++)
            if (same_addr(&found[f].addr, &a)) found[f].skip_until = INT64_MAX;
        return;
    }
    linking.end = now() + 60000;
    say(linking.from, "Type %06d on the keyboard, then Enter.", e->status);
}

// ---- commands ------------------------------------------------------------------------------------------------------
static void forget(int i)
{
    ble_gap_unpair(&dev[i].addr);
    if (dev[i].conn != BLE_HS_CONN_HANDLE_NONE) ble_gap_terminate(dev[i].conn, BLE_ERR_REM_USER_CONN_TERM);
    dev[i].paired = dev[i].known = false;
}

static void list(port_t to)
{
    int n = 0;
    for (int i = 0; i < DEVICES; i++) {
        if (!dev[i].paired) continue;
        n++;
        char battery[12] = "";
        if (dev[i].ready && dev[i].battery >= 0) snprintf(battery, sizeof battery, "%d %%", dev[i].battery);
        say(to, "%d  %-8s  %-10s  %-5s  %s", i + 1, kind_name(dev[i].kinds), dev[i].ready ? "connected" : dev[i].refused ? "PAIR AGAIN" : "away", battery, dev[i].name);
    }
    if (!n) say(to, "No devices are paired.");
    if (wants_code[0]) say(to, "%s wants a code: pair it with a command.", wants_code);
}

static void begin(int what, port_t from, int seconds)
{
    job.what = what; job.from = from; job.first = 0; job.kinds = 0; job.target = -1;
    job.end = now() + seconds * 1000; job.beat = now() + 1000;
    if (what != WATCH) founds = heard = 0;
}

static void command(event_t *e)
{
    char *word = strtok(e->text, " "), *arg = strtok(NULL, " ");
    port_t to = e->from;
    if (job.what != IDLE) {                                     // a new command ends the old one
        bool stop = word && !strcasecmp(word, "STOP");
        if (linking.device >= 0 && linking.fresh) link_fails("Stopped.");
        else job_ends(stop && job.what != PAIR ? NULL : "Stopped.");
        if (stop) return;
    }
    for (char *c = arg; c && *c; c++) *c = toupper((unsigned char)*c);
    int number = arg ? atoi(arg) : 0;
    if (!word) {
        say(to, "la486 Bluetooth receiver, version %s", esp_app_get_description()->version);
    } else if (!strcasecmp(word, "LIST")) {
        list(to);
    } else if (!strcasecmp(word, "SCAN")) {
        begin(SCAN, to, number > 0 && number <= 300 ? number : 10);
        return;
    } else if (!strcasecmp(word, "PAIR")) {
        if (arg && !arg[1] && arg[0] >= 'A' && arg[0] < 'A' + founds) {
            int f = arg[0] - 'A', n = founds;
            begin(PAIR, to, 90);
            founds = n;                                         // the letters stay
            job.target = f;
            return;
        }
        uint8_t k = !arg ? 0 : !strcmp(arg, "KEYBOARD") ? HID_KEYBOARD : !strcmp(arg, "MOUSE") ? HID_MOUSE : !strcmp(arg, "PAD") || !strcmp(arg, "GAMEPAD") ? HID_PAD : 0;
        if (!k) { say(to, "!PAIR what? A letter from SCAN, or KEYBOARD, MOUSE, PAD."); return; }
        begin(PAIR, to, 60);
        job.kinds = k;
        say(to, "Put the %s into pairing mode.", kind_name(k));
        return;
    } else if (!strcasecmp(word, "FORGET")) {
        bool all = arg && !strcmp(arg, "ALL");
        if (!all && (number < 1 || number > DEVICES || !dev[number - 1].paired)) { say(to, "!FORGET which one? A number from LIST, or ALL."); return; }
        for (int i = 0; i < DEVICES; i++)
            if (dev[i].paired && (all || i == number - 1)) { say(to, "Forgotten: %s", dev[i].name); forget(i); }
        save();
    } else if (!strcasecmp(word, "SPEED")) {
        if (arg) {
            if (number < 1 || number > 7) { say(to, "!SPEED 1 to 7; 4 is the mouse's own."); return; }
            mouse_speed = number;
            nvs_set_u8(flash, "speed", number);
            nvs_commit(flash);
        }
        say(to, "Mouse speed %d of 7", mouse_speed);
    } else if (!strcasecmp(word, "PAD")) {                      // Select and Start change it, too, but only until the next start
        if (arg) {
            bool keys = !strcmp(arg, "KEYS");
            if (!keys && strcmp(arg, "JOYSTICK")) { say(to, "!PAD JOYSTICK or PAD KEYS."); return; }
            radio_set_pad_keys(keys);
            nvs_set_u8(flash, "padkeys", keys);
            nvs_commit(flash);
        }
        say(to, "Gamepad: %s", radio_pad_keys() ? "keys" : "joystick");
    } else if (!strcasecmp(word, "WATCH")) {
        begin(WATCH, to, 24 * 3600);
        watcher = to;
        return;
    } else if (strcasecmp(word, "STOP")) {
        say(to, "!Commands: LIST, SCAN, PAIR, FORGET, SPEED, PAD, WATCH, STOP");
        return;
    }
    good(to);
}

// ---- ten times a second --------------------------------------------------------------------------------------------
static int best(uint8_t kinds, bool unknown_too, int least)
{
    int b = -1;
    for (int f = 0; f < founds; f++) {
        uint8_t k = radio_kinds(found[f].appearance);
        if (!found[f].hid || !found[f].open || now() > found[f].last + 3000 || now() < found[f].skip_until || found[f].rssi < least || (kinds && !(k & kinds) && !(unknown_too && !k))) continue;
        if (b < 0 || found[f].rssi > found[b].rssi) b = f;
    }
    return b;
}

static void tick(void)
{
    static int held;
    static int64_t auto_first;
    int64_t t = now();
    held = gpio_get_level(BUTTON) ? 0 : held + 1;
    if (held == 2 && job.what == IDLE) begin(PAIR, FROM_NOBODY, 60);
    if (held == 50) {
        ESP_LOGW(TAG, "all devices forgotten");
        for (int i = 0; i < DEVICES; i++) if (dev[i].paired) forget(i);
        save();
    }
    if (linking.device >= 0 && linking.secure_at && t >= linking.secure_at) secure();
    if (linking.device >= 0 && t > linking.end) link_fails("Nothing came of it in time.");
    if (founds == FOUND && job.what == IDLE) founds = 0;        // strangers with changing addresses

    if (job.what == SCAN) {
        for (int f = 0; f < founds; f++) {
            if (!found[f].hid || found[f].shown || (!found[f].name[0] && t < found[f].since + 1500)) continue;
            found[f].shown = true;
            say(job.from, "%c  %-8s  %4d dBm  %s%s", 'A' + f, kind_name(radio_kinds(found[f].appearance)), found[f].rssi,
                found[f].name[0] ? found[f].name : "(no name)", found[f].open ? "" : "  (not in pairing mode)");
        }
        if (t > job.end) {
            say(job.from, "%d Bluetooth devices heard, %d of them for us.", heard, founds);
            job_ends(NULL);
        }
    } else if (job.what == PAIR && linking.device < 0 && !setting_up && !ble_gap_conn_active()) {
        int f = job.target >= 0 ? job.target : best(job.kinds, t > job.end - 55000, -127);
        if (f >= 0 && !job.first) job.first = t;                // a little time for a stronger one, and for the name
        if (f >= 0 && (job.target >= 0 || t > job.first + 1500)) pair(f);
        else if (t > job.end) job_ends("Nothing found in pairing mode.");
    } else if ((job.what == IDLE || job.what == WATCH) && linking.device < 0 && !setting_up && no_keyboard() && !ble_gap_conn_active()) {
        int f = best(HID_KEYBOARD, false, job.what == WATCH ? NEAR - 15 : NEAR);
        if (f < 0) auto_first = 0;
        else if (!auto_first) auto_first = t;
        else if (t > auto_first + 1500) { auto_first = 0; pair(f); }
    }
    listen();
}

static void refresh(void *arg)                                  // in the timer's task: goes on while a device is being set up
{
    radio_refresh();
    port_t to = job.from;
    if (to && job.what != IDLE && now() >= job.beat) { job.beat = now() + 1000; say_wait(to); }
}

void app_main(void)
{
    events = xQueueCreate(32, sizeof(event_t));
    esp_err_t r = nvs_flash_init();
    if (r == ESP_ERR_NVS_NO_FREE_PAGES || r == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        ESP_ERROR_CHECK(nvs_flash_erase());
        r = nvs_flash_init();
    }
    ESP_ERROR_CHECK(r);
    ESP_ERROR_CHECK(nvs_open("la486", NVS_READWRITE, &flash));
    gpio_config_t b = {.pin_bit_mask = 1ULL << BUTTON, .mode = GPIO_MODE_INPUT, .pull_up_en = 1};
    gpio_config(&b);
    line_start();
    xTaskCreate(setup, "setup", 8192, NULL, 1, &setup_task);
    radio_start();
    load();
    esp_timer_handle_t timer;
    ESP_ERROR_CHECK(esp_timer_create(&(esp_timer_create_args_t){.callback = refresh, .name = "alive"}, &timer));
    ESP_ERROR_CHECK(esp_timer_start_periodic(timer, 100000));
    ESP_LOGI(TAG, "ready, version %s", esp_app_get_description()->version);

    int64_t next = 0;
    for (;;) {
        event_t e;
        if (xQueueReceive(events, &e, pdMS_TO_TICKS(50))) {
            switch (e.what) {
            case EV_COMMAND:   command(&e); break;
            case EV_CONNECTED: connected(&e); break;
            case EV_ENCRYPTED: encrypted(&e); break;
            case EV_CODE:      code_wanted(&e); break;
            case EV_GONE:
                if (linking.device != e.device || setting_up) break;      // the setup ends with an error by itself
                if (e.status != BLE_HS_HCI_ERR(BLE_ERR_CONN_ESTABLISHMENT)) link_fails("The device ended the connection.");
                else if (!try_again()) link_fails("No connection.");
                break;
            case EV_SET_UP:    set_up(&e); break;
            case EV_LIGHTS:    if (e.status != lights) radio_lights(lights = e.status); break;
            case EV_SEEN:
                if (linking.device >= 0 || setting_up || job.what == PAIR || !dev[e.status].paired || ble_gap_conn_active()) break;
                linking.device = e.status; linking.fresh = false; linking.from = FROM_NOBODY; linking.encrypted = false; linking.tries = 0; linking.end = now() + 10000;
                if (!radio_connect(e.status, &dev[e.status].addr, 4000, 0)) link_fails("No connection.");
                break;
            }
        }
        if (now() >= next || linking.secure_at) { next = now() + 100; tick(); }
    }
}
