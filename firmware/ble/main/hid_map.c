#include "hid_map.h"
#include <string.h>

enum { PAGE_DESKTOP = 1, PAGE_KEYS = 7, PAGE_LIGHTS = 8, PAGE_BUTTONS = 9 };
enum { X = 0x30, Y = 0x31, Z = 0x32, RX = 0x33, RY = 0x34, RZ = 0x35, HAT = 0x39 };

void hid_state_clear(hid_state_t *s)
{
    memset(s, 0, sizeof *s);
    memset(s->axis, 128, sizeof s->axis);
}

typedef struct { uint16_t page; int32_t min, max; uint32_t size, count; uint8_t id; } global_t;

static bool interesting(uint8_t kind, uint8_t type, uint16_t page, uint16_t usage)
{
    if (type == HID_OUTPUT)
        return kind == HID_KEYBOARD && page == PAGE_LIGHTS;
    switch (kind) {
    case HID_KEYBOARD: return page == PAGE_KEYS;
    case HID_MOUSE:    return page == PAGE_BUTTONS || (page == PAGE_DESKTOP && (usage == X || usage == Y));
    case HID_PAD:      return page == PAGE_BUTTONS || (page == PAGE_DESKTOP && ((usage >= X && usage <= RZ) || usage == HAT));
    }
    return false;
}

static void add(hid_map_t *m, hid_field_t f)
{
    if (!interesting(f.kind, f.type, f.page, f.usage))
        return;
    hid_field_t *last = m->n ? &m->f[m->n - 1] : NULL;
    if (last && !f.array && !last->array && last->report == f.report && last->type == f.type && last->kind == f.kind && last->page == f.page
        && last->size == f.size && last->bit + last->size * last->count == f.bit && last->usage + last->count == f.usage && f.count == 1) {
        last->count++;                                          // the next one of a row
    } else if (m->n < HID_FIELDS) {
        m->f[m->n++] = f;
    } else {
        return;
    }
    if (f.type == HID_INPUT)
        m->kinds |= f.kind;
    if (f.type == HID_INPUT && f.kind == HID_PAD && f.page == PAGE_BUTTONS && f.usage + f.count - 1 > m->pad_buttons)
        m->pad_buttons = f.usage + f.count - 1;
}

void hid_map_parse(hid_map_t *m, uint8_t service, const uint8_t *map, size_t len)
{
    global_t g = {0}, stack[4];
    int depth = 0, level = 0, kind_level = 0;
    uint8_t kind = 0;
    uint32_t usage[32], first = 0, last = 0;                    // usages with their page in the upper half
    int usages = 0;
    bool range = false;
    struct { uint16_t report; uint8_t type; uint16_t bits; } at[16];
    int ats = 0;

    for (size_t p = 0; p < len;) {
        uint8_t head = map[p++];
        if (head == 0xFE) {                                     // a long item: nobody uses them
            if (p + 2 > len) break;
            p += 2 + map[p];
            continue;
        }
        size_t n = (head & 3) == 3 ? 4 : head & 3;
        if (p + n > len) break;
        uint32_t u = 0;
        for (size_t i = 0; i < n; i++) u |= (uint32_t)map[p + i] << 8 * i;
        int32_t v = n == 1 ? (int8_t)u : n == 2 ? (int16_t)u : (int32_t)u;
        p += n;

        switch (head & 0xFC) {
        case 0x04: g.page = u; break;
        case 0x14: g.min = v; break;
        case 0x24: g.max = g.min >= 0 ? (int32_t)u : v; break;  // FFh with a minimum of 0 means 255
        case 0x74: g.size = u; break;
        case 0x84: g.id = u; break;
        case 0x94: g.count = u; break;
        case 0xA4: if (depth < 4) stack[depth++] = g; break;
        case 0xB4: if (depth > 0) g = stack[--depth]; break;
        case 0x08: if (usages < 32) usage[usages++] = n == 4 ? u : (uint32_t)g.page << 16 | u; break;
        case 0x18: first = n == 4 ? u : (uint32_t)g.page << 16 | u; range = true; break;
        case 0x28: last = n == 4 ? u : (uint32_t)g.page << 16 | u; range = true; break;
        case 0xA0:
            level++;
            if (u == 1 && usages) {                             // an application collection
                uint32_t a = usage[usages - 1];
                kind = a == 0x10006 || a == 0x10007 ? HID_KEYBOARD : a == 0x10002 ? HID_MOUSE : a == 0x10004 || a == 0x10005 ? HID_PAD : 0;
                kind_level = level;
            }
            usages = 0; range = false;
            break;
        case 0xC0:
            if (level == kind_level) kind = 0;
            if (level) level--;
            usages = 0; range = false;
            break;
        case 0x80: case 0x90: case 0xB0: {                      // input, output, feature
            uint8_t type = (head & 0xFC) == 0x80 ? HID_INPUT : (head & 0xFC) == 0x90 ? HID_OUTPUT : 3;
            uint16_t report = service << 8 | g.id;
            int i = 0;
            while (i < ats && (at[i].report != report || at[i].type != type)) i++;
            if (i == ats) {
                if (ats == 16) return;
                at[ats].report = report; at[ats].type = type; at[ats++].bits = 0;
            }
            uint16_t bit = at[i].bits;
            at[i].bits += g.size * g.count;
            if (!(u & 1) && kind && type != 3 && g.size && g.size <= 32) {    // no constant, that is padding
                hid_field_t f = {.report = report, .type = type, .kind = kind, .array = !(u & 2), .size = g.size, .count = 1, .bit = bit,
                    .min = g.min, .max = g.max};
                if (f.array) {
                    uint32_t a = range ? first : usages ? usage[0] : 0;
                    f.page = a >> 16; f.usage = a; f.count = g.count;
                    add(m, f);
                } else if (range && last - first + 1 >= g.count && g.count) {
                    f.page = first >> 16; f.usage = first; f.count = g.count;
                    add(m, f);
                } else {
                    for (uint32_t k = 0; k < g.count && k < 256; k++, f.bit += g.size) {
                        uint32_t a = range ? (first + k <= last ? first + k : 0) : k < (uint32_t)usages ? usage[k] : usages ? usage[usages - 1] : 0;
                        f.page = a >> 16; f.usage = a;
                        if (a) add(m, f);
                    }
                }
            }
            usages = 0; range = false;
            break;
        }
        }
    }
    bool z = false, rx = false;
    for (int i = 0; i < m->n; i++)
        if (m->f[i].kind == HID_PAD && m->f[i].page == PAGE_DESKTOP)
            for (int k = 0; k < m->f[i].count; k++) {
                z  |= m->f[i].usage + k == RZ;
                rx |= m->f[i].usage + k == RX;
            }
    m->right_is_rx = rx && !z;
}

bool hid_map_uses(const hid_map_t *m, uint16_t report, uint8_t type)
{
    for (int i = 0; i < m->n; i++)
        if (m->f[i].report == report && m->f[i].type == type) return true;
    return false;
}

static bool element(const hid_field_t *f, int k, const uint8_t *data, size_t len, int32_t *value)
{
    uint32_t bit = f->bit + k * f->size, v = 0;
    if (bit + f->size > len * 8) return false;                  // a shorter report than the map says
    for (int i = 0; i < f->size; i++, bit++)
        v |= (uint32_t)(data[bit >> 3] >> (bit & 7) & 1) << i;
    if (f->min < 0 && f->size < 32 && v >> (f->size - 1)) v |= ~0u << f->size;
    *value = v;
    return true;
}

// Android's and Xbox's order, for gamepads with more than 12 buttons: A B C X Y Z L1 R1 L2 R2 Select Start Home and the sticks
static const uint16_t many[] = {PAD_A, PAD_B, 0, PAD_X, PAD_Y, 0, PAD_L, PAD_R, 0, 0, PAD_SELECT, PAD_START};
static const uint16_t few[]  = {PAD_A, PAD_B, PAD_X, PAD_Y, PAD_L, PAD_R, PAD_SELECT, PAD_START};
static const uint16_t hat[]  = {PAD_UP, PAD_UP | PAD_RIGHT, PAD_RIGHT, PAD_DOWN | PAD_RIGHT, PAD_DOWN, PAD_DOWN | PAD_LEFT, PAD_LEFT, PAD_UP | PAD_LEFT};

static uint8_t axis(const hid_field_t *f, int32_t v)
{
    if (f->max <= f->min) return 128;
    if (v < f->min) v = f->min;
    if (v > f->max) v = f->max;
    return ((int64_t)v - f->min) * 255 / ((int64_t)f->max - f->min);
}

int hid_report(const hid_map_t *m, hid_state_t *s, uint16_t report, const uint8_t *data, size_t len)
{
    int kinds = 0, slot = -1;
    uint8_t mods = 0, n = 0, key[HID_KEYS], buttons = 0;
    uint16_t pad = 0;
    bool confused = false, pad_buttons = false, pad_hat = false;

    s->dx = s->dy = 0;
    for (int i = 0; i < m->n; i++) {
        const hid_field_t *f = &m->f[i];
        if (f->report != report || f->type != HID_INPUT) continue;
        for (int k = 0; k < f->count; k++) {
            int32_t v;
            if (!element(f, k, data, len, &v)) break;
            uint16_t u = f->usage + k;
            kinds |= f->kind;
            if (f->kind == HID_KEYBOARD) {
                if (f->array) u = v < f->min || v > f->max ? 0 : f->usage + (v - f->min);
                else if (!v) continue;
                if (u >= 0xE0 && u <= 0xE7) mods |= 1 << (u - 0xE0);
                else if (u >= 1 && u <= 3) confused = true;     // too many keys held
                else if (u && u < 256 && n < HID_KEYS) key[n++] = u;
            } else if (f->kind == HID_MOUSE) {
                if (f->page == PAGE_BUTTONS) { if (v && u >= 1 && u <= 3) buttons |= 1 << (u - 1); }
                else if (u == X) s->dx += v;
                else if (u == Y) s->dy += v;
            } else if (f->page == PAGE_BUTTONS) {
                pad_buttons = true;
                if (!v || !u) continue;
                if (m->pad_buttons > 12) { if (u <= 12) pad |= many[u - 1]; }
                else if (u <= 8) pad |= few[u - 1];
            } else if (u == HAT) {
                pad_hat = true;
                if (v >= f->min && v - f->min < 8) pad |= hat[v - f->min];
            } else if (u == X) s->axis[0] = axis(f, v);
            else if (u == Y) s->axis[1] = axis(f, v);
            else if (u == (m->right_is_rx ? RX : Z)) s->axis[2] = axis(f, v);
            else if (u == (m->right_is_rx ? RY : RZ)) s->axis[3] = axis(f, v);
        }
    }
    if (kinds & HID_MOUSE) s->buttons = buttons;
    if (pad_buttons) s->pad = (s->pad & 0xF00) | (pad & 0x0FF);
    if (pad_hat) s->pad = (s->pad & 0x0FF) | (pad & 0xF00);
    if (kinds & HID_KEYBOARD) {
        if (confused) return kinds & ~HID_KEYBOARD;
        for (int i = 3; i >= 0; i--)
            if (!s->kb[i].used) slot = i;
        for (int i = 0; i < 4; i++)
            if (s->kb[i].used && s->kb[i].report == report) slot = i;
        if (slot < 0) return kinds & ~HID_KEYBOARD;
        s->kb[slot].used = true; s->kb[slot].report = report; s->kb[slot].mods = mods; s->kb[slot].n = n;
        memcpy(s->kb[slot].key, key, n);
        s->mods = 0; s->n = 0;
        for (int i = 0; i < 4; i++) {
            if (!s->kb[i].used) continue;
            s->mods |= s->kb[i].mods;
            for (int k = 0; k < s->kb[i].n; k++)
                if (s->n < HID_KEYS && !memchr(s->key, s->kb[i].key[k], s->n)) s->key[s->n++] = s->kb[i].key[k];
        }
    }
    return kinds;
}

size_t hid_lights(const hid_map_t *m, uint16_t report, uint8_t lights, uint8_t *data, size_t room)
{
    size_t len = 0;
    memset(data, 0, room);
    for (int i = 0; i < m->n; i++) {
        const hid_field_t *f = &m->f[i];
        if (f->report != report || f->type != HID_OUTPUT || f->array || f->size != 1) continue;
        for (int k = 0; k < f->count; k++) {
            unsigned bit = f->bit + k, u = f->usage + k;
            if (bit / 8 >= room) break;
            if (bit / 8 + 1 > len) len = bit / 8 + 1;
            if (u >= 1 && u <= 3 && lights >> (u - 1) & 1) data[bit / 8] |= 1 << (bit & 7);
        }
    }
    return len;
}

void hid_four_keys(uint8_t sent[4], const uint8_t *held, int n)
{
    uint8_t next[4] = {0};
    int k = 0;
    for (int i = 0; i < 4; i++)
        if (sent[i] && memchr(held, sent[i], n)) next[k++] = sent[i];
    for (int i = 0; i < n && k < 4; i++)
        if (!memchr(next, held[i], k)) next[k++] = held[i];
    memcpy(sent, next, 4);
}
