// Bluetooth LE: finds keyboards, mice and gamepads, connects to them and turns their reports into those of docs/bluetooth.md.
// ESP-IDF's own HID host (esp_hid) is no use here: with NimBLE it finds no reports (v6.0.3), and it does not wait for the encryption.
#include "app.h"
#include "esp_attr.h"
#include "esp_log.h"
#include "esp_random.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "host/util/util.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include <string.h>

static const char *TAG = "radio";
enum { HID_SERVICE = 0x1812, REPORT_MAP = 0x2A4B, REPORT = 0x2A4D, BATTERY = 0x2A19, DEVICE_NAME = 0x2A00, CCC = 0x2902, REPORT_REF = 0x2908 };

device_t dev[DEVICES];
found_t found[FOUND];
int founds;
volatile int heard;
volatile port_t watcher;
volatile int mouse_speed = 4;

static SemaphoreHandle_t lock;                                  // dev[].state, found[]
static listen_t listening;
static uint8_t sent_keys[4], sent_mods;
void ble_store_config_init(void);

bool same_addr(const ble_addr_t *a, const ble_addr_t *b)      // types 2 and 3: an address that the controller has resolved
{
    return (a->type & 1) == (b->type & 1) && !memcmp(a->val, b->val, 6);
}

uint8_t radio_kinds(uint16_t appearance)
{
    return appearance == 0x3C1 ? HID_KEYBOARD : appearance == 0x3C2 ? HID_MOUSE : appearance == 0x3C3 || appearance == 0x3C4 ? HID_PAD : 0;
}

// ---- reports -------------------------------------------------------------------------------------------------------
static pad_t pad;

static void keyboards(bool always)                              // all of them, and a gamepad's keys, are one keyboard for the PC
{
    uint8_t mods = pad.mods, held[DEVICES * HID_KEYS + sizeof pad.key], key[4];
    int n = 0;
    for (int i = 0; i < DEVICES; i++) {
        if (!dev[i].ready) continue;
        mods |= dev[i].state.mods;
        memcpy(held + n, dev[i].state.key, dev[i].state.n);
        n += dev[i].state.n;
    }
    memcpy(held + n, pad.key, pad.n);
    n += pad.n;
    memcpy(key, sent_keys, 4);
    hid_four_keys(key, held, n);
    if (!always && mods == sent_mods && !memcmp(key, sent_keys, 4)) return;
    sent_mods = mods;
    memcpy(sent_keys, key, 4);
    send_keyboard(mods, key);
}

static void mice(int dx, int dy)
{
    static const uint8_t speed[] = {4, 6, 10, 16, 24, 36, 64};  // sixteenths
    static int rest_x, rest_y;
    static uint8_t sent;
    uint8_t buttons = 0;
    for (int i = 0; i < DEVICES; i++)
        if (dev[i].ready) buttons |= dev[i].state.buttons;
    rest_x += dx * speed[mouse_speed - 1]; rest_y += dy * speed[mouse_speed - 1];
    int x = rest_x / 16, y = rest_y / 16;
    rest_x -= x * 16; rest_y -= y * 16;
    if (!x && !y && buttons == sent) return;
    sent = buttons;
    send_mouse(buttons, x, y);
}

static const hid_state_t *pads(void)                            // the first gamepad is the PC's; NULL: none
{
    for (int i = 0; i < DEVICES; i++)
        if (dev[i].ready && dev[i].map.kinds & HID_PAD) {
            pad_update(&pad, dev[i].state.pad, dev[i].state.axis, now());
            return &dev[i].state;
        }
    pad_clear(&pad);
    return NULL;
}

static void joystick(const hid_state_t *s)
{
    if (s && !pad.keys) send_pad(pad.buttons, (uint8_t[]){pad.xy[0], pad.xy[1], s->axis[2], s->axis[3]});
}

bool radio_pad_keys(void) { return pad.keys; }

void radio_set_pad_keys(bool keys)                              // what is held changes with it
{
    xSemaphoreTake(lock, portMAX_DELAY);
    pad.keys = keys;
    pads();
    keyboards(false);
    xSemaphoreGive(lock);
    radio_refresh();
}

void radio_refresh(void)
{
    uint8_t kinds = 0;
    xSemaphoreTake(lock, portMAX_DELAY);
    for (int i = 0; i < DEVICES; i++)
        if (dev[i].ready) kinds |= dev[i].map.kinds;
    const hid_state_t *p = pads();
    if (p) kinds |= HID_KEYBOARD;                               // Enter and Esc at least
    if (pad.keys) kinds &= ~HID_PAD;                            // the PC sees no joystick then
    send_alive(kinds);
    if (kinds & HID_KEYBOARD) keyboards(true);
    joystick(p);
    xSemaphoreGive(lock);
}

static void incoming(int i, uint16_t handle, const struct os_mbuf *om)
{
    device_t *d = &dev[i];
    uint8_t b[64];
    uint16_t n = 0;
    int k = 0;
    while (k < d->ins && d->in[k].handle != handle) k++;
    if (!d->ready || k == d->ins || ble_hs_mbuf_to_flat(om, b, sizeof b, &n)) return;
    xSemaphoreTake(lock, portMAX_DELAY);
    hid_state_t *s = &d->state;
    int kinds = hid_report(&d->map, s, d->in[k].report, b, n);
    if (kinds & HID_PAD) joystick(pads());
    if (kinds & (HID_KEYBOARD | HID_PAD)) keyboards(false);
    if (kinds & HID_MOUSE) mice(s->dx, s->dy);
    port_t w = watcher;
    if (w) {
        char hex[3 * 24 + 1] = "";
        for (int h = 0; h < n && h < 24; h++) snprintf(hex + 3 * h, 4, " %02x", b[h]);
        if (kinds & HID_KEYBOARD) say_if_room(w, "%d keyboard  shifts %02x  keys %02x %02x %02x %02x  |%s", i + 1, sent_mods, sent_keys[0], sent_keys[1], sent_keys[2], sent_keys[3], hex);
        else if (kinds & HID_MOUSE) say_if_room(w, "%d mouse  buttons %x  %+d %+d  |%s", i + 1, s->buttons, (int)s->dx, (int)s->dy, hex);
        else if (kinds & HID_PAD) say_if_room(w, "%d gamepad  %s  buttons %03x  left %d %d  right %d %d  |%s", i + 1, pad.keys ? "keys" : "joystick", s->pad, s->axis[0], s->axis[1], s->axis[2], s->axis[3], hex);
        else say_if_room(w, "%d ignored  report %x  |%s", i + 1, d->in[k].report, hex);
    }
    xSemaphoreGive(lock);
}

static void silent(int i)                                       // gone: nothing is held any more
{
    xSemaphoreTake(lock, portMAX_DELAY);
    bool was = dev[i].ready;
    dev[i].ready = false;
    hid_state_clear(&dev[i].state);
    if (was) { pads(); keyboards(false); mice(0, 0); }
    xSemaphoreGive(lock);
    if (was) radio_refresh();
}

// ---- finding devices -----------------------------------------------------------------------------------------------
static void advertised(const struct ble_gap_disc_desc *a)
{
    static uint8_t who[64][6];
    int h = 0;
    while (h < heard && memcmp(who[h], a->addr.val, 6)) h++;
    if (h == heard && h < 64) { memcpy(who[h], a->addr.val, 6); heard = h + 1; }
    for (int i = 0; i < DEVICES; i++)
        if (dev[i].paired && same_addr(&dev[i].addr, &a->addr)) {
            if (dev[i].conn == BLE_HS_CONN_HANDLE_NONE && now() >= dev[i].not_before && a->event_type <= BLE_HCI_ADV_RPT_EVTYPE_DIR_IND) {
                dev[i].not_before = now() + 3000;
                tell(&(event_t){.what = EV_SEEN, .status = i});
            }
            return;
        }
    struct ble_hs_adv_fields f;
    if (!a->length_data || ble_hs_adv_parse_fields(&f, a->data, a->length_data)) return;
    bool hid = f.appearance_is_present && f.appearance >> 6 == 0x3C0 >> 6;
    for (int k = 0; k < f.num_uuids16; k++) hid |= ble_uuid_u16(&f.uuids16[k].u) == HID_SERVICE;
    xSemaphoreTake(lock, portMAX_DELAY);
    int i = 0;
    while (i < founds && !same_addr(&found[i].addr, &a->addr)) i++;
    if (i < founds || (hid && founds < FOUND)) {
        found_t *d = &found[i];
        if (i == founds) { *d = (found_t){.addr = a->addr, .since = now()}; founds++; }
        d->rssi = a->rssi;
        d->event = a->event_type;
        d->last = now();
        d->hid |= hid;
        if (f.flags) d->flags = f.flags;
        if (f.flags) d->open = f.flags & (BLE_HS_ADV_F_DISC_LTD | BLE_HS_ADV_F_DISC_GEN);
        if (f.appearance_is_present) d->appearance = f.appearance;
        if (f.name_len && (f.name_is_complete || !d->name[0])) {
            int n = f.name_len < NAME - 1 ? f.name_len : NAME - 1;
            memcpy(d->name, f.name, n);
            d->name[n] = 0;
        }
    }
    xSemaphoreGive(lock);
}

static int gap_event(struct ble_gap_event *e, void *arg)
{
    int i = (intptr_t)arg;
    struct ble_gap_conn_desc c;
    switch (e->type) {
    case BLE_GAP_EVENT_DISC:
        advertised(&e->disc);
        break;
    case BLE_GAP_EVENT_CONNECT:
        if (!e->connect.status) dev[i].conn = e->connect.conn_handle;
        tell(&(event_t){.what = EV_CONNECTED, .status = e->connect.status, .device = i, .conn = e->connect.conn_handle});
        break;
    case BLE_GAP_EVENT_ENC_CHANGE:
        if (!e->enc_change.status && dev[i].known) dev[i].ready = true;      // the key that woke it is on its way already
        if (!ble_gap_conn_find(e->enc_change.conn_handle, &c))
            ESP_LOGI(TAG, "device %d: encrypted %d, status %x, bonded %d, key of %d bytes, every %d.%02d ms", i + 1, c.sec_state.encrypted, e->enc_change.status, c.sec_state.bonded, c.sec_state.key_size, c.conn_itvl * 5 / 4, c.conn_itvl * 125 % 100);
        tell(&(event_t){.what = EV_ENCRYPTED, .status = e->enc_change.status, .conn = e->enc_change.conn_handle});
        break;
    case BLE_GAP_EVENT_DISCONNECT:
        ESP_LOGI(TAG, "device %d gone, reason %x", i + 1, e->disconnect.reason);
        dev[i].conn = BLE_HS_CONN_HANDLE_NONE;
        silent(i);
        tell(&(event_t){.what = EV_GONE, .status = e->disconnect.reason, .device = i, .conn = e->disconnect.conn.conn_handle});
        break;
    case BLE_GAP_EVENT_NOTIFY_RX:
        incoming(i, e->notify_rx.attr_handle, e->notify_rx.om);
        break;
    case BLE_GAP_EVENT_CONN_UPDATE:
        if (!ble_gap_conn_find(e->conn_update.conn_handle, &c))
            ESP_LOGI(TAG, "device %d: status %x, every %d.%02d ms, latency %d", i + 1, e->conn_update.status, c.conn_itvl * 5 / 4, c.conn_itvl * 125 % 100, c.conn_latency);
        break;
    case BLE_GAP_EVENT_L2CAP_UPDATE_REQ:
    case BLE_GAP_EVENT_CONN_UPDATE_REQ:
        ESP_LOGI(TAG, "device %d asks for %d to %d, latency %d", i + 1, e->conn_update_req.peer_params->itvl_min, e->conn_update_req.peer_params->itvl_max, e->conn_update_req.peer_params->latency);
        break;
    case BLE_GAP_EVENT_PASSKEY_ACTION:
        if (e->passkey.params.action == BLE_SM_IOACT_DISP) {
            struct ble_sm_io io = {.action = BLE_SM_IOACT_DISP, .passkey = esp_random() % 1000000};
            int rc = ble_sm_inject_io(e->passkey.conn_handle, &io);
            if (rc) ESP_LOGW(TAG, "code not taken: %d", rc);
            tell(&(event_t){.what = EV_CODE, .status = io.passkey, .conn = e->passkey.conn_handle});
        } else {
            ESP_LOGW(TAG, "pairing asks for action %d", e->passkey.params.action);
        }
        break;
    case BLE_GAP_EVENT_REPEAT_PAIRING:
        if (!ble_gap_conn_find(e->repeat_pairing.conn_handle, &c)) ble_store_util_delete_peer(&c.peer_id_addr);
        return BLE_GAP_REPEAT_PAIRING_RETRY;
    }
    return 0;
}

void radio_listen(listen_t how)
{
    if (ble_gap_conn_active()) return;                          // connecting; main.c calls again afterwards
    if (ble_gap_disc_active()) {
        if (how == listening) return;
        ble_gap_disc_cancel();
    }
    listening = how;
    if (how == QUIET) return;
    // every report counts, not only the first of a device: a paired one that comes back looks like before
    struct ble_gap_disc_params p = {.itvl = 96, .window = how == FOR_NEW ? 80 : 48, .passive = how == FOR_KNOWN};
    int rc = ble_gap_disc(BLE_OWN_ADDR_PUBLIC, BLE_HS_FOREVER, &p, gap_event, NULL);
    if (rc) ESP_LOGW(TAG, "scan: %d", rc);
}

// Some keyboards never answer an ESP32-C6: https://github.com/espressif/esp-idf/issues/19289. Its Bluetooth library promises the first packet right
// after the connection request, is not ready by then, and starts one interval later. Most devices wait for that, some do not (seen with a ProtoArc
// XK04). So a window of 10 ms is promised here instead of 2.5, and the first packet is sent later in it. The library keeps both in its record of the
// connection: the first function fills it in, and soon after the second one is called the time of the first packet is taken from it.
// (main/CMakeLists.txt: --wrap) The places are those of ESP-IDF 6.0.3; if the expected values are not there, nothing is changed.
enum { WINDOW_SIZE = 83, WINDOW_OFFSET = 150, WINDOW = 8 };         // in 1.25 ms; the window has to be shorter than the interval
static const struct { uint8_t least, most, start; } way[] = {{9, 12, 2}, {24, 40, 3}, {9, 12, 4}, {24, 40, 6}};
static volatile uint8_t window_start;
static uint8_t *volatile connection;
void __real_r_ble_lll_conn_master_common_init(uint8_t *record);
void __wrap_r_ble_lll_conn_master_common_init(uint8_t *record)
{
    __real_r_ble_lll_conn_master_common_init(record);
    bool known = record[WINDOW_SIZE] == 2 && !record[WINDOW_OFFSET] && !record[WINDOW_OFFSET + 1];
    if (known) record[WINDOW_SIZE] = WINDOW;
    connection = known ? record : NULL;
}
int __real_r_ble_ll_init_rx_pkt_in(int kind, void *packet, void *header, int more);
int IRAM_ATTR __wrap_r_ble_ll_init_rx_pkt_in(int kind, void *packet, void *header, int more)
{
    if (connection) connection[WINDOW_OFFSET] = window_start;
    return __real_r_ble_ll_init_rx_pkt_in(kind, packet, header, more);
}

bool radio_connect(int i, const ble_addr_t *addr, int ms, int attempt)
{
    int w = attempt % (int)(sizeof way / sizeof *way);
    window_start = way[w].start;
    if (ble_gap_disc_active()) ble_gap_disc_cancel();
    struct ble_gap_conn_params p = {.scan_itvl = 48, .scan_window = 48, .itvl_min = way[w].least, .itvl_max = way[w].most, .supervision_timeout = 400};
    int rc = ble_gap_connect(BLE_OWN_ADDR_PUBLIC, addr, ms, &p, gap_event, (void *)(intptr_t)i);
    if (rc) ESP_LOGW(TAG, "connect: %d", rc);
    else ESP_LOGI(TAG, "device %d: attempt %d, interval %d-%d, start %d%s", i + 1, attempt + 1, way[w].least, way[w].most, way[w].start,
                  connection ? "" : " (NOT SET: another Bluetooth library?)");
    return !rc;
}

// ---- what a device has to offer. The calls wait for NimBLE's callbacks; every one of these ends, at the latest after 30 s ----------
static SemaphoreHandle_t done;
static int result;
static struct { struct ble_gatt_svc s[3]; int n; } services;
static struct { struct ble_gatt_chr c[32]; int n; } chars;
static struct { uint16_t ccc, ref; } descs;
static struct { uint8_t b[2048]; int n; uint16_t handle; } value;

static int waited(int rc)
{
    if (rc) return rc;
    xSemaphoreTake(done, portMAX_DELAY);
    return result == BLE_HS_EDONE ? 0 : result;
}
static int finish(int status) { result = status; xSemaphoreGive(done); return 0; }

static int on_service(uint16_t conn, const struct ble_gatt_error *e, const struct ble_gatt_svc *s, void *arg)
{
    if (e->status) return finish(e->status);
    if (services.n < 3) services.s[services.n++] = *s;
    return 0;
}
static int on_char(uint16_t conn, const struct ble_gatt_error *e, const struct ble_gatt_chr *c, void *arg)
{
    if (e->status) return finish(e->status);
    if (chars.n < 32) chars.c[chars.n++] = *c;
    return 0;
}
static int on_desc(uint16_t conn, const struct ble_gatt_error *e, uint16_t chr, const struct ble_gatt_dsc *d, void *arg)
{
    if (e->status) return finish(e->status);
    if (ble_uuid_u16(&d->uuid.u) == CCC) descs.ccc = d->handle;
    if (ble_uuid_u16(&d->uuid.u) == REPORT_REF) descs.ref = d->handle;
    return 0;
}
static int on_value(uint16_t conn, const struct ble_gatt_error *e, struct ble_gatt_attr *a, void *more)
{
    if (e->status) return finish(e->status);
    uint16_t n = 0;
    ble_hs_mbuf_to_flat(a->om, value.b + value.n, sizeof value.b - value.n, &n);
    value.n += n;
    value.handle = a->handle;
    return more ? 0 : finish(0);
}
static int on_written(uint16_t conn, const struct ble_gatt_error *e, struct ble_gatt_attr *a, void *arg) { return finish(e->status); }
static int on_mtu(uint16_t conn, const struct ble_gatt_error *e, uint16_t mtu, void *arg) { return finish(e->status); }

static int read_long(uint16_t conn, uint16_t handle)
{
    value.n = 0;
    return waited(ble_gattc_read_long(conn, handle, 0, on_value, (void *)1));
}
static int read_kind(uint16_t conn, uint16_t uuid)              // the first value of this kind, wherever it is
{
    ble_uuid16_t u = BLE_UUID16_INIT(uuid);
    value.n = 0;
    return waited(ble_gattc_read_by_uuid(conn, 1, 0xFFFF, &u.u, on_value, (void *)1));
}

static int explore(device_t *d)
{
    const uint16_t conn = d->conn;
    static const ble_uuid16_t hid = BLE_UUID16_INIT(HID_SERVICE);
    memset(&d->map, 0, sizeof d->map);
    d->ins = 0;
    memset(&d->out, 0, sizeof d->out);
    waited(ble_gattc_exchange_mtu(conn, on_mtu, NULL));         // some devices refuse; then it is 23
    services.n = 0;
    int rc = waited(ble_gattc_disc_svc_by_uuid(conn, &hid.u, on_service, NULL));
    if (rc) return rc;
    for (int s = 0; s < services.n; s++) {
        chars.n = 0;
        if ((rc = waited(ble_gattc_disc_all_chrs(conn, services.s[s].start_handle, services.s[s].end_handle, on_char, NULL)))) return rc;
        for (int k = 0; k < chars.n; k++)
            if (ble_uuid_u16(&chars.c[k].uuid.u) == REPORT_MAP) {
                if ((rc = read_long(conn, chars.c[k].val_handle))) return rc;
                hid_map_parse(&d->map, s, value.b, value.n);
                ESP_LOGI(TAG, "report map of %d bytes, %d fields, kinds %x", value.n, d->map.n, d->map.kinds);
                for (int at = 0; at < value.n; at += 32) ESP_LOG_BUFFER_HEX(TAG, value.b + at, value.n - at < 32 ? value.n - at : 32);
            }
        for (int k = 0; k < chars.n; k++) {
            const struct ble_gatt_chr *c = &chars.c[k];
            uint16_t end = k + 1 < chars.n ? chars.c[k + 1].def_handle - 1 : services.s[s].end_handle;
            if (ble_uuid_u16(&c->uuid.u) != REPORT || end <= c->val_handle) continue;
            memset(&descs, 0, sizeof descs);
            if ((rc = waited(ble_gattc_disc_all_dscs(conn, c->val_handle, end, on_desc, NULL)))) return rc;
            if (!descs.ref) continue;
            if ((rc = read_long(conn, descs.ref))) return rc;
            if (value.n < 2) continue;
            uint16_t report = s << 8 | value.b[0];
            uint8_t type = value.b[1];
            if (!hid_map_uses(&d->map, report, type)) continue;
            if (type == HID_INPUT && descs.ccc && d->ins < 12) {
                d->in[d->ins].handle = c->val_handle; d->in[d->ins].ccc = descs.ccc; d->in[d->ins++].report = report;
            } else if (type == HID_OUTPUT && !d->out.handle) {
                d->out.handle = c->val_handle; d->out.report = report; d->out.quiet = c->properties & BLE_GATT_CHR_PROP_WRITE_NO_RSP;
            }
        }
    }
    if (!d->name[0] && !read_kind(conn, DEVICE_NAME)) {
        int n = value.n < NAME - 1 ? value.n : NAME - 1;
        memcpy(d->name, value.b, n);
        d->name[n] = 0;
    }
    return 0;
}

int radio_setup(int i)
{
    device_t *d = &dev[i];
    int rc = 0;
    if (!d->known) {
        if ((rc = explore(d))) return rc;
        if (!d->map.kinds || !d->ins) return 0;                 // nothing for us, main.c says so
        hid_state_clear(&d->state);
        d->known = true;
        if (d->conn != BLE_HS_CONN_HANDLE_NONE) d->ready = true;
    }
    for (int k = 0; k < d->ins && !rc; k++)
        rc = waited(ble_gattc_write_flat(d->conn, d->in[k].ccc, (uint8_t[]){1, 0}, 2, on_written, NULL));
    if (rc) { d->known = false; return rc; }                    // other handles than before: explore again next time
    d->battery = !read_kind(d->conn, BATTERY) && value.n ? value.b[0] : -1;
    return 0;
}

void radio_lights(uint8_t lights)
{
    uint8_t b[8];
    for (int i = 0; i < DEVICES; i++) {
        device_t *d = &dev[i];
        if (!d->ready || !d->out.handle) continue;
        size_t n = hid_lights(&d->map, d->out.report, lights, b, sizeof b);
        if (n && d->out.quiet) ble_gattc_write_no_rsp_flat(d->conn, d->out.handle, b, n);
        else if (n) ble_gattc_write_flat(d->conn, d->out.handle, b, n, NULL, NULL);
    }
}

// ---- start ---------------------------------------------------------------------------------------------------------
static SemaphoreHandle_t synced;
static void on_sync(void) { ble_hs_util_ensure_addr(0); xSemaphoreGive(synced); }
static void on_reset(int reason) { ESP_LOGE(TAG, "NimBLE starts again: %d", reason); }
static void host(void *arg) { nimble_port_run(); nimble_port_freertos_deinit(); }

void radio_start(void)
{
    lock = xSemaphoreCreateMutex();
    done = xSemaphoreCreateBinary();
    synced = xSemaphoreCreateBinary();
    for (int i = 0; i < DEVICES; i++) { dev[i].conn = BLE_HS_CONN_HANDLE_NONE; dev[i].battery = -1; hid_state_clear(&dev[i].state); }
    ESP_ERROR_CHECK(nimble_port_init());
    ble_hs_cfg.sync_cb = on_sync;
    ble_hs_cfg.reset_cb = on_reset;
    ble_hs_cfg.store_status_cb = ble_store_util_status_rr;
    ble_hs_cfg.sm_io_cap = BLE_HS_IO_DISPLAY_ONLY;              // a code is shown if the device insists on one
    ble_hs_cfg.sm_bonding = 1;
    ble_hs_cfg.sm_mitm = 0;
    ble_hs_cfg.sm_sc = 1;
    ble_hs_cfg.sm_our_key_dist = ble_hs_cfg.sm_their_key_dist = BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID;
    ble_store_config_init();
    nimble_port_freertos_init(host);
    xSemaphoreTake(synced, portMAX_DELAY);
}
