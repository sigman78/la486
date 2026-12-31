# ESP32-C6 as central: some keyboards never answer (ESP-IDF issue 19289)

What we found on 2026-12-29, and a comment for <https://github.com/espressif/esp-idf/issues/19289>, not posted yet.

## Record

- **Error:** the connection is reported as made, and 6 connection intervals later it ends with 0x3E (NimBLE: 0x23E). Seen with a ProtoArc XK04; a Logitech MX Master 4 and
  an 8BitDo Ultimate 2C connect to the same firmware.
- **With:** ESP-IDF v6.0.3, `esp32c6-bt-lib` 31fbe4b (controller 18aafc6), ESP32-C6FH8 v0.2, NimBLE. The library of 2026-12-17 (45e0ec19) fails in the same way; its timing was not traced.
- **Cause:** the start of the first packet. The C6 sends it one interval later than its connection request promises, and at the very start of the window. Starting later in the window cures it.
- **Workaround:** `main/radio.c`, the two `__wrap_` functions. Remove them when Espressif has repaired it.
- **Not the cause:** connection interval (7.5 to 100 ms), signal strength, NimBLE's first control procedure, channel selection algorithm 2.
- **A trap:** the window offset in the library's connection record is overwritten when the request has been sent. A value set before that has no effect; two of our early tests were worthless for this reason.

| Variant, 15 ms interval, in turn | Connected | First event used |
|---|---|---|
| A: library as it is | 0 of 4 | no, 15 ms late |
| B: window of 10 ms promised, start 2.5 ms into it | 4 of 4 | yes |
| C: start 1.25 ms into the usual window of 2.5 ms | 3 of 3 | yes |
| D: window of 10 ms promised, start as it is | 0 of 3 | no, 15 ms late |

**Still open:** why the late packet is fatal for this keyboard. Either it gives up when its first window stays empty, or it opens its receiver slightly late and never hears a packet
at the very start of a window; the unchanged C6 sends exactly there in every event. In 4 of the 7 good attempts the first event got no answer either, so an unanswered first event alone
does no harm. The test for it is prepared (start later in the window, but skip the first event on purpose) and has not been run with the keyboard yet.

## Draft of the comment

Everything below the line is the comment.

---

I can reproduce this with another keyboard and traced it: **the C6 misses the first connection event.** It sends its first packet one connection interval after the transmit window that its own CONNECT_IND announced.
Moving the start of the first event by one unit (1.25 ms), still inside the announced window, makes the keyboard connect every time.

**Setup**

- ESP-IDF v6.0.3, `esp32c6-bt-lib` 31fbe4b (`ble controller commit:[18aafc6]`), NimBLE host, built with idf.py on Linux
- ESP32-C6FH8 revision v0.2 (Waveshare ESP32-C6-Zero), USB powered, 160 MHz, `CONFIG_COMPILER_OPTIMIZATION_SIZE=y`, `CONFIG_BT_CTRL_RUN_IN_FLASH_ONLY` not set
- C6 as central, legacy `ble_gap_connect`, 1M PHY, no other connection
- Peripheral: ProtoArc XK04 keyboard. Two other HID devices (a mouse and a gamepad) connect with the same firmware
- The library from the release/v6.0 branch of 2026-12-17 (45e0ec19) fails in the same way (not traced)

**Expected:** the first packet is sent inside the transmit window announced in CONNECT_IND (Core spec, Vol 6, Part B, 4.5.3).

**Actual:** the connection is reported as established, the keyboard never answers, and it ends with 0x3E after 6 intervals.

**What the controller does**

I wrapped the library's trace calls (`r_ble_log_internal_x0..x3`) with `--wrap` and added timestamps. With no other connection, the first anchor point is the end of CONNECT_IND + 1.25 ms + WinOffset × 1.25 ms,
and WinOffset is 0. So the controller has 1.25 ms from the end of CONNECT_IND to the first packet. From the interrupt after CONNECT_IND to `r_ble_lll_sched_insert` it needs about 1.3 ms.
The first event is then already in the past, and `r_ble_lll_conn_reschedule_event` moves on to the next one:

```
t [us]  event
19604   r_ble_lll_recycle_sch_entry                 interrupt, CONNECT_IND has been sent
20282   r_ble_ll_init_rx_pkt_in
20504   r_ble_lll_conn_calc_first_anchor_point      the anchor point is at t = 20847
20898   r_ble_lll_sched_insert                      51 us too late
20951   r_ble_lll_conn_reschedule_event             -> next event
21021   r_ble_lll_conn_master_new
35847   first packet, exactly one interval (15 ms) after the anchor point
```

The channels agree with it: the first one used is that of event 1 (2 × hop), never that of event 0.

**Test**

Four variants in turn, same keyboard, same session, 15 ms interval:

| WinSize in CONNECT_IND | Start of the first event in the window | Entered in the schedule | First packet | Connected |
|---|---|---|---|---|
| 2 (library as it is) | 0 | 51 to 104 us too late | anchor + 15 ms | 0 of 4 |
| 8 | 0 | 94 to 144 us too late | anchor + 15 ms | 0 of 3 |
| 2 | +1.25 ms | 1125 to 1220 us early | in time | 3 of 3 |
| 8 | +2.5 ms | 2430 to 2504 us early | in time | 4 of 4 |

10 earlier attempts with the unchanged start, at intervals of 15 and 50 ms, failed in the same way.

The hooks cost time as well: about 0.3 us a call, 123 calls in this path, together about 40 us. So the library alone is late by less than the table says. But it fails in the same way without any hook,
and an entry has to be made some time before the event starts.

**Not settled:** why this is fatal for the keyboard. It may give up when the first window stays empty, or it may open its receiver slightly late: with WinOffset 0 the C6 sends at the
very start of the window in every later event, too. In 4 of the 7 good attempts the first event got no answer either and the second or third did. Starting later in the window avoids both.

**Workaround** (for exactly this library version: the offsets are those of its connection record)

```c
// target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=r_ble_lll_conn_master_common_init" "-Wl,--wrap=r_ble_ll_init_rx_pkt_in")
static uint8_t *volatile connection;
void __real_r_ble_lll_conn_master_common_init(uint8_t *record);
void __wrap_r_ble_lll_conn_master_common_init(uint8_t *record)
{
    __real_r_ble_lll_conn_master_common_init(record);
    // WinSize 2, WinOffset 0: otherwise it is another library
    connection = record[83] == 2 && !record[150] && !record[151] ? record : NULL;
}
int __real_r_ble_ll_init_rx_pkt_in(int kind, void *packet, void *header, int more);
int IRAM_ATTR __wrap_r_ble_ll_init_rx_pkt_in(int kind, void *packet, void *header, int more)
{
    if (connection) connection[150] = 1;            // start 1.25 ms into the window. CONNECT_IND has been sent, it stays as it is
    return __real_r_ble_ll_init_rx_pkt_in(kind, packet, header, more);
}
```

**Question to Espressif:** could the controller place the first event later inside the window that it announces, or announce a WinOffset that it can meet?
@hasantr, it would be interesting whether this makes your AULA F75 connect.

I have no over-the-air capture; the times are the controller's own. I can send the complete trace logs.
