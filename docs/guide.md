# Using the PC

For a board that runs already; the [README](../README.md) has the way there. The commands run on the computer at US1, in this repository.

## Copy files

With DOS at its prompt:

```bash
tools/send.py mygame/ 'C:\GAMES'                        # to the PC
tools/send.py --get 'C:\GAMES\DOOM\DOOM00.PCX' .        # from the PC
```

`tools/console.py` turns the terminal into the PC's keyboard; Ctrl-] ends it.

## Take a screenshot

```bash
tools/shot.py picture.png
```

It works while a DOS program runs. [More about it](development.md#screenshots-over-the-serial-cable).

## Start without a computer

Written into the board's flash, the PC starts by itself when the board gets power:

```bash
openFPGALoader -b ulx3s --dump-flash --file-size 16777216 flash-before.bin    # keep what is in the flash now
openFPGALoader -b ulx3s -f la486-ulx3s-85f.bit                                # into the flash
```

To go back, write `flash-before.bin` the same way.

## Setup and clock

Press Del at the start for Setup; Ctrl-Alt-Del restarts the PC. If the start screen is gone too fast, turn "Quick boot" off. What is changed there is
kept in the flash, in two blocks near its end: F90000h and FD0000h.

The date and time come from the board's clock chip. It needs a CR1225 battery in the board's holder to go on without power. DOS's `date`
and `time` set it, and so does every run of `tools/send.py`; `tools/send.py --time --quit` does only that.

## The keyboard as a mouse

Type `mouse` before starting a program that needs one. It loads `KEYMOUSE` and FreeDOS's mouse driver, CTMOUSE. Scroll Lock then switches
between keyboard and mouse. For keyboards without that key, `mouse F12` or `mouse F11` adds another one. `mouse 6` starts with speed 6 of 7;
without a number it is 4.

| Keys | While the mouse is on |
|---|---|
| Arrows, keypad | move, faster the longer they are held; slowly with Shift |
| Space, Z, keypad 5 | left button |
| X, keypad + | right button |
| C, keypad - | middle button |
| [ and ] | slower and faster |

All other keys keep working. Protected-mode games such as Wing take the keyboard for themselves: press Scroll Lock when the game is running, and again to
play on with the keys. Such a game gets every key as well, also while the mouse is on.

## Bluetooth keyboard, mouse and gamepad

This needs an ESP32-C6 with [la486's firmware](bluetooth.md#the-firmware-on-the-c6) on the header J2 ([wiring](bluetooth.md#wiring)) and a bitstream from release v0.4 on. `ble` in DOS opens a menu: `A` adds a
device, `Del` removes one, `+` and `-` change the mouse's speed, `G` makes the gamepad a joystick or keys, Esc ends it. The same with commands:

| Command | What it does |
|---|---|
| `ble list` | the paired devices, and whether they are connected |
| `ble scan` | what is in pairing mode nearby, with letters |
| `ble pair mouse` | waits for a mouse in pairing mode and pairs it; also `keyboard`, `pad`, or a letter from `ble scan` |
| `ble forget 2` | removes a paired device; `ble forget all` removes all of them |
| `ble speed 3` | the mouse's speed, 1 to 7; 4 is its own. It is kept |
| `ble pad keys` | the gamepad is keys; `ble pad joystick`: a joystick. It is kept |

Esc ends a command that waits. The first keyboard is paired from a computer, with [`tools/ble.py`](bluetooth.md#pairing-the-first-keyboard).

A program that needs a mouse also needs a mouse driver: type `ctmouse /3` once after each start. A keyboard on US2 goes before the Bluetooth one.

A gamepad is a **joystick** at first. Choose the joystick in the game's own setup or menu, and calibrate it there if the game asks for it. For games
without a joystick hold Select and press Start: now it is **keys**. The same again changes back. That is for the moment; after a start the gamepad is what `ble pad` or `G` in the menu of `ble` has set.

| On the gamepad | Joystick | Keys |
|---|---|---|
| cross, left stick | the joystick | arrows |
| A, B, X, Y | buttons 1 to 4 | Ctrl, Alt, Space, Shift |
| L, R | Page Up, Page Down | the same |
| Start, Select | Enter, Esc | the same |

## Expanded memory (EMS)

Some older games and demos ask for it. It comes from FreeDOS's Jemm, and only while you want it:

```
ems             on
ems off         off again
```

While it is on, DOS runs in the CPU's virtual 8086 mode. Programs that switch to protected mode by themselves may refuse to start then; `ems off` helps.

The card image of a release has no Jemm. A card made with `tools/make_card.py` from FreeDOS's full image has it, and the command `ems`. By hand it is
`JEMM386 LOAD I=D000-DFFF`. The `I=` is needed: without it Jemm finds no place for its page frame and only warns, and the program then loads its data
over the BIOS's.

Second Reality by Future Crew plays from start to end this way, with "SoundBlaster (mono)".
