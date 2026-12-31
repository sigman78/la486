# Bluetooth keyboard, mouse and gamepad

It works on the board: the firmware (`firmware/ble/`), `tools/ble.py`, `BLE.COM`, and the FPGA's side for keyboard, mouse, gamepad and commands. Still to do: F8h (commands over the
board's serial cable), so `tools/ble.py` needs the C6's own USB port for now. Numbers marked *estimate* are not measured.

An ESP32-C6 on the ULX3S's header receives Bluetooth LE keyboards, mice and gamepads. The PC sees its usual PS/2 keyboard, PS/2 mouse and
game port, so everything works without a driver: Setup, DOS, and games that take the hardware for themselves.

```
keyboard )                        serial, 1 Mbit/s         +-> keyboard, mouse, game port
mouse    ) ~~~ BLE ~~~ ESP32-C6 <------------------> FPGA -+-> ports 20Ch, 20Dh <-> BLE.COM in DOS
gamepad  )                |                                +-> US1's serial line <-> tools/ble.py on the computer
                          +--- its own USB (for development) ----------------------> tools/ble.py --port
```

## What has to work

1. A keyboard, a mouse and a gamepad at the same time. They come back by themselves after a power-off.
2. The **first keyboard can be paired without having one**, from the computer at the other end of the serial cable.
3. A DOS program lists the devices, pairs and removes them.
4. A lost connection never leaves a key or a button pressed.
5. A USB keyboard on US2 goes on working.

## Limits

- **Bluetooth LE only.** The C6 has no Bluetooth Classic. PS4, PS5 and Switch 1 gamepads and old keyboards and mice cannot connect. Xbox gamepads
  (model 1914) can, with firmware 5.15 or later.
- Three connections at once, which is NimBLE's default.
- The PC's virtual mouse has three buttons and no wheel.
- Four keys at once besides Shift, Ctrl, Alt, as with USB keyboards here.

## Wiring

The board is a Waveshare ESP32-C6-Zero. The edge with its power pins fits one row of the ULX3S's header J2, so it plugs in without wires: **the USB-C connector
at the end of J2 with 5V and 27**, nine pins in one row.

| ESP32-C6-Zero, from the USB-C connector on | ULX3S, J2 | FPGA ball | |
|---|---|---|---|
| 5V | OUT5V (or IN5V) | | |
| GND | GND | | |
| 3V3 | GP27 | D13 | **leave this pin off**, see below |
| GPIO0 | GP26 (or GN26) | B13 (C13) | from the C6 |
| GPIO1 | GP25 (or GN25) | D14 (E14) | to the C6 |
| GPIO2 to 5 | 24 to 21 | | not used; inputs on both sides |

- **Either row will do.** Both 5V pins are bridged to the board's 5 V, unless somebody cut the bridges D51 and D52. The FPGA listens to GP26 and GN26, which
  its pull-ups hold high, and sends on GP25 and GN25.
- **No pin at 3V3.** That is the C6 board's own 3.3 V, and it would meet an FPGA pin. la486 does not drive that pin, but another bitstream may.
- **Not one position further out:** then the C6 gets its supply the wrong way round. The 5V pin has to sit in the header's last hole. Turned round or moved inward, it gets no power.
- **Which side hangs over:** pins soldered to the lower or to the upper side of the C6 board decide that. Better outward: the antenna is at the end opposite the USB-C connector,
  and the ULX3S's copper below it costs range.
- **Both USB cables at once are fine.** The C6 board has a diode from its USB connector to its 5V pin (D1), the ULX3S one behind US1 (D8), so neither feeds the other's computer.
  The C6's USB then supplies the ULX3S as well.
- The ULX3S can be switched off while its 5 V stays on, and with it the C6. The C6 therefore drives its line with the lowest strength.
- GPIO0 and 1 have no other task here. The C6 reads 4, 5, 8, 9 and 15 at its start; 8 is the board's light and 9 the BOOT button. J2's pins 18 to 27 are shared with nothing.

## The firmware on the C6

Connect the C6's own USB port to the computer. `la486-ble-esp32c6.zip` of the release has the firmware; [esptool](https://github.com/espressif/esptool) writes it:

```bash
unzip la486-ble-esp32c6.zip && cd la486-ble-esp32c6
python -m esptool --chip esp32c6 -p /dev/ttyACM0 write-flash @flash_args
tools/ble.py --port /dev/ttyACM0 pair keyboard          # from this repository; the keyboard in pairing mode
```

A newer firmware goes over an older one the same way, and the pairings stay. To build it, take ESP-IDF v6.0.3: `cd firmware/ble && idf.py build flash`.

## The line between the C6 and the FPGA

1 Mbit/s, 8N1: 48 clocks a bit of the FPGA's USB clock, exactly. Bit 7 tells the two kinds of traffic apart.

**From the C6.** A byte with bit 7 set starts a report. The FPGA takes reports for itself, programs never see them.

| First byte | Report | Bytes that follow, before the sum |
|---|---|---|
| 80h | sign of life, every 100 ms | what is connected: bit 0 keyboard, bit 1 mouse, bit 2 joystick |
| 81h | keyboard | modifiers, four keys (HID codes, 0 for none) |
| 82h | mouse | buttons, X, Y (signed) |
| 83h | joystick | left right up down A B X Y / L R Select Start (2 bytes), X, Y, then X, Y of the right stick, which the FPGA passes over |

The last byte makes the sum of the whole report 0. The FPGA drops a report with a wrong sum, and an unfinished one after 1 ms of silence.

Every other byte is text (7 bits), the answer to a command, and goes into a buffer of 2 KB. Reports go out first, also in the middle of a text; only a report
itself is never interrupted. So a long list does not slow the mouse down.

**To the C6.** A byte with bit 7 set carries the keyboard's lights in its low three bits; the FPGA sends it on every change and after every sign of life.
Everything else is text, commands.

**Lost bytes and lost links.** The C6 repeats the keyboard's and the gamepad's state with every sign of life, so a dropped report is made good within 100 ms.
The FPGA's keyboard logic takes a repeated report for no change, and the repeat of a held key goes on. When a device's bit goes away, or no sign of life
comes for 350 ms, the FPGA lets go of all its keys and buttons, as it does for a USB device that is unplugged.

## The gamepad

A joystick of the time had two axes and two to four buttons. The C6 decides what a gamepad becomes (`main/pad.c`), so another mapping needs new firmware only.

| On the gamepad | Joystick | Keys |
|---|---|---|
| cross, left stick | the joystick | arrows |
| A, B, X, Y | buttons 1 to 4 | Ctrl, Alt, Space, Shift |
| L, R | Page Up, Page Down | the same |
| Start | Enter | the same |
| Select | Esc, when it is let go | the same |

- **Start with Select held** changes from one to the other until the next start, `PAD KEYS` and `PAD JOYSTICK` for good. As keys the PC sees no joystick.
- **The right stick and the triggers** do nothing. As a second joystick the right stick would only be in the way of games that look for a second player.
- **Corners:** games ask for the joystick's corners when they calibrate. A stick moves in a circle and never gets there, so the C6 stretches the circle to a square.
  The cross and the stick then reach the same ends, and one calibration is good for both.
- **The keys are part of the keyboard's report,** also Enter and Esc of the joystick, so the PC has a keyboard as soon as a gamepad is there. A USB keyboard on US2 goes
  first here as well: beside it the joystick works, the gamepad's keys do not.

## Commands

Plain text, one command a line, capitals or not. `BLE.COM` and `tools/ble.py` hand over what was typed and print what comes back, so a new command needs
new firmware only.

| Command | What it does |
|---|---|
| (an empty line) | name and version of the firmware |
| `LIST` | the paired devices: number, kind, name, connected or not, battery |
| `SCAN [seconds]` | devices in pairing mode nearby, with letters A, B, C and their signal strength; 10 seconds. The last line counts all Bluetooth devices heard |
| `PAIR B` | pairs a device of the last `SCAN` |
| `PAIR KEYBOARD`, `MOUSE` or `PAD` | waits up to 60 seconds for one of that kind in pairing mode and takes the one with the strongest signal |
| `FORGET 2`, `FORGET ALL` | removes a paired device |
| `SPEED [1-7]` | shows or sets the mouse's speed; stays in the C6's flash |
| `PAD [JOYSTICK or KEYS]` | shows or sets what a gamepad is for the PC; stays in the C6's flash |
| `WATCH` | shows every report as text, to test a device |
| `STOP` | ends `SCAN`, `PAIR` or `WATCH` |

- An answer is lines of text. The last line is a full stop, or `!` and the reason for a failure.
- While a command takes its time, the C6 sends a 00h every second. Both programs skip it, and give up after 3 seconds without a byte.
- The C6 sends text only as an answer. Its log goes to its own USB port.
- Device names come as UTF-8; what is not ASCII is shown as `?`.

## Pairing the first keyboard

Without a keyboard nobody can type `BLE PAIR`. There are three ways that need none.

### 1. `tools/ble.py`, over the serial cable

The usual way. The cable at US1 is there already, and the PC may be in any state: in Setup, without a card, or hung.

```
$ tools/ble.py pair keyboard
Put the keyboard into pairing mode.
Found: Example K1, -48 dBm
Type 482913 on the keyboard, then Enter.
Paired: Example K1, keyboard, battery 80 %
```

The code appears only if the keyboard asks for one.

**The path through the FPGA.** Bytes from the computer are typed as keys (`host_port.v`). F8h, a code that no key has, starts a line for the C6 instead:

```
computer -> FPGA:   F8h  PAIR KEYBOARD  00h        nothing of it is typed; a byte below 20h ends the line
FPGA -> computer:   the answer, bit 7 set in every byte
```

- Bit 7 tells the answer from the PC's debug output, which shares the line and is ASCII, unless a program writes
  something else to port E9h. The tool shows only the answer.
- The answer goes to whoever asked last: to the serial line after F8h, to port 20Ch after a write there. The buffer is emptied at every change.
- While a program has the serial port for itself (`RECV.COM`, `SHOT.COM`), F8h is data like any other byte, and an answer waits.
- A byte with bit 7 set breaks an unfinished line off, so that a stopped tool cannot swallow the next keys.

**The tool:**

| | |
|---|---|
| `tools/ble.py` | the list of devices |
| `tools/ble.py COMMAND...` | any command from the table above |
| `tools/ble.py watch` | reports as they arrive: does the keyboard reach the C6? Ctrl-C sends `STOP` |
| `--port /dev/ttyACM0` | straight to the C6's own USB port: the same text, without F8h and bit 7. The tool knows that port by its USB ID, 303A:1001 |

- It needs Python's standard library only and uses `/dev/ttyUSB0` unless told otherwise, as the other tools do.
- It starts with an empty line (F8h 00h). An older bitstream types that as two codes that no key has. Without an answer the tool sends nothing more, or the
  letters would arrive as keys, and says what to look at: the bitstream's version, the wires, the C6's firmware.
- It returns 0 after a full stop and 1 after `!` or silence, for use in scripts.

### 2. `tools/ble.py --port`, over the C6's USB

The same before the C6 is wired to the board, and with any bitstream. Pairings are in the C6's flash, so a keyboard paired this way works as soon as the wires
are connected. This is also how the firmware is tested first.

### 3. The C6 alone

As long as no keyboard is paired, the C6 looks for one and takes the first in pairing mode that is close. The BOOT button starts a search of 60 seconds
for any device, held for 5 seconds it forgets all of them. Neither way can show a code: a keyboard that wants one is left alone, and `LIST` names it.

## BLE.COM

`dos/ble.S`, for everything after the first keyboard. `BLE` alone opens a menu: the paired devices, asked for once a second, and keys to add one (`SCAN`, then `PAIR` with its letter),
to remove one, to change the mouse's speed and to make the gamepad a joystick or keys (`G`; with an older firmware in the C6 it is not there). It shows the receiver's lines as they are and looks only at how they start. With its output in a file `BLE` sends `LIST` instead.
`BLE PAIR MOUSE` sends the rest of its command line. Esc or Ctrl-C sends `STOP`, `BLE /?` shows the commands. Like `tools/ble.py` it starts with an empty line and waits for the receiver's name, so what is left of an earlier answer is not taken for the new one. The exit code
is 0 after a full stop and 1 after `!`, silence or a missing receiver.

| Port | Read | Write |
|---|---|---|
| 20Ch | the next byte of the answer; it leaves the buffer | a byte to the C6, only while bit 3 of 20Dh is 0 |
| 20Dh | bits 7-4: 0110, bit 3: still sending, bit 2: overflow, bit 1: signs of life arrive, bit 0: a byte is there | anything: empties the buffer, clears the overflow |

These are laid out like 208h and 209h. An older bitstream reads FFh at 20Dh, and `BLE.COM` says so. The buffer holds 2048 bytes.

## In the FPGA

Three patches for open486, with a define `BLE_PORT`: `patches/0019` for the line, keyboard, mouse and lights, `patches/0020` for the two ports with their buffer, `patches/0021` for the
gamepad. Still to do: F8h.

- **`ble_port.v`:** the receiver and sender of the line, the reports' sum and signs of life.
- **`ble_text.v`:** the two ports and the buffer, on the PC's clock.
- **`usb_ports.v`:** its outputs already are what `usb_keyboard.v`, `usb_mouse.v` and the game port need. The reports of the C6 join there. **USB goes first:** a
  keyboard on US2 has the keyboard for as long as it is plugged in, so there is always a way in with a cable; the same for a mouse. Two gamepads act as one.
- **`host_port.v`:** F8h and the way back.
- **`gameport.v`:** axes with 8 bits instead of left, centre, right. The time of an axis is 24 to 1124 µs. A cross moves it to the ends.
  open486's own two modes of a gamepad stay for one on USB; the C6 never sends what would switch them.
  **Readings are 4.7 µs apart at least** while there is a joystick. Games time an axis by counting readings, and many stop at a fixed number: Golden Axe takes 255. An AT needed
  more than a millisecond for them, this PC 124 µs (measured), so a stick at rest was all the way right and down.

Cost, *estimate*: 350 to 500 cells and one block RAM. Free are 4,800 cells and 39 block RAMs. If the chip gets too full, the USB host is the reserve:
950 cells.

## In the C6

`firmware/ble/`, with ESP-IDF v6.0 and NimBLE.

- **HID over BLE** by a client of our own (`main/radio.c`), straight on NimBLE. ESP-IDF's `esp_hid` cannot be used: in v6.0.3 its NimBLE half finds no reports on any
  device, because the code for them stands in the branch for another service, and it reads the report map before the connection is encrypted.
- **The first packet:** some keyboards never answered the C6, every connection ended with error 0x3E ([ESP-IDF issue 19289](https://github.com/espressif/esp-idf/issues/19289), our record in `firmware/ble/esp-idf-19289.md`).
  Espressif's Bluetooth library announces the first packet right after the connection request, is not ready by then, and starts one interval later. Most devices wait, some
  give up. The firmware announces a window of 10 ms and starts 2.5 ms into it, by two hooks into the closed library (`--wrap`). They depend on the library's version: with
  another ESP-IDF than 6.0.3 look for `NOT SET` in the log (`tools/ble.py -v`).
- **Pairing:** the C6 says that it has a display and does not insist on a code. So only a keyboard that insists on a code asks for one.
- **Coming back:** some devices (an 8BitDo gamepad) ask for the encryption themselves, a tenth of a second after the connection, and NimBLE starts it then. Started by the firmware
  as well, it was started twice: the connection broke with error 0x3D or stayed deaf for 40 seconds. So a gamepad gets 0.7 seconds to ask; other devices are encrypted at
  once. If the setup fails after that, the next attempt does it the other way.
- **Setting up a device** has a task of its own, so commands are answered while a device takes its time. It is given up after 10 seconds, a new device after 20.
- **Report formats:** a parser for the device's report map (`main/hid_map.c`) finds the fields: keys, buttons, X and Y of any size, sticks and cross.
- **Gamepad:** `main/pad.c`, see above.
- **Mouse:** movement times the speed, sent in steps of at most 127, the remainder kept.
- **Connections:** the C6 asks for 11 to 15 ms between reports; the device may choose another time (a keyboard took 30 ms). Paired devices that are away are looked for all the time; they announce themselves
  when they are used. What a device offers is kept until the C6 restarts, so the key that wakes a keyboard arrives.
- **Pairings, speed and the gamepad's mode** are in its flash; room for eight devices (the default is three).

## Tests

- **`firmware/ble/test/run.sh`:** the parser with typical report maps and with damaged ones, what a gamepad becomes, and `tools/ble.py` against a model of the C6, straight and through a model of
  the FPGA with debug output in between. A few seconds, on the computer.
- **`sim/ble.sh`:** `ble_port.v`, `ble_text.v` and the game port alone. Reports in the middle of texts, wrong sums, missing bytes, signs of life that stop: at the end no key is held.
- **`sim/dos_ble.sh`:** `BLE.COM` in an emulated PC: the menu key by key, slow answers, Esc, Ctrl-C, leftovers, silence, no receiver, no ports. A second.
- **`sim/ble_board.sh`:** `BLE.COM` on the whole simulated board, with a model of the C6.
- **`sim/pad_board.sh`:** a program on the whole simulated board times the joystick's axes and reads its buttons.
- **`sim/ulx3s.sh` with a model of the C6:** a key opens Setup; a line after F8h reaches the model and the answer comes back; nothing of it is typed; the same through
  20Ch from a small test program.
- **On the board:** typing, a mouse in `vc`, a game with a gamepad; each device switched off with a key held; both power-on orders; the C6 unplugged.

## Steps

| Step | Done when |
|---|---|
| 1. Firmware and `tools/ble.py --port`, without the board | keyboard and mouse pair, come back after a power-off, and `watch` shows their reports |
| 2. FPGA, first in simulation | a keyboard paired from the computer opens Setup, the mouse moves in DOS |
| 3. `BLE.COM` | a second device is paired in DOS |
| 4. Gamepad | a game calibrates and plays with it |

Step 1 comes first because it settles the largest risk, whether the devices at hand work with NimBLE, and needs neither wires nor a new bitstream.

## Decisions

- **An external C6, not the ESP32 on the board.** That one shares pins with the SD card, and one of them (GPIO12) has to be low at its start. It would add Bluetooth
  Classic. It stays in reset.
- **A serial line, not USB.** The C6's USB port is a serial and JTAG port only; it cannot be a keyboard on US2.
- **Reports, not PS/2 bytes.** The first plan had the ESP32 send the bytes of a PS/2 keyboard. With reports the FPGA knows what is held and can let go of it, and it
  has the translation and the key repeat already.
- **Commands as text.** The binary protocol of [hidwarp](https://github.com/sigman78/hidwarp) needs COBS and a CRC on both ends. Text is easy in assembly, and a terminal
  is enough to try it.
- **NimBLE, not Bluepad32.** Bluepad32 supports the C6 and knows many gamepads, but it is built on BTstack, whose license excludes commercial use.

## Open

- Other keys for a game of its own: a command that a batch file gives before it starts the game.
- Whether mice with their own formats, such as Logitech's, work without extras.
