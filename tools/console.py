#!/usr/bin/env python3
"""Type on the PC from this computer, over the board's USB serial port, and see its debug output.

    tools/console.py                   the terminal's keys go to the PC; Ctrl-] ends
    tools/console.py --type 'ver\\n'    these keys only, then listen; \\n \\t \\e, and names: '<Del>' '<F10>' '<Up>' '<C-A-Del>'
    tools/console.py --for 20          end after 20 seconds
    tools/console.py --log FILE        write down everything the PC prints
    tools/console.py --type '<Del>' --keys-file FILE     no board: the keys for sim/ulx3s.sh +keys=FILE

The board is shared: take it first (fpga-lease take --for 20m --what "..."). Standard library only.
The board's design (UART_KBD) takes every byte as a scan code of a PS/2 keyboard, set 2. US layout.
"""
import argparse, os, re, select, sys, termios, time, tty

CODE = dict(zip("abcdefghijklmnopqrstuvwxyz", (0x1C, 0x32, 0x21, 0x23, 0x24, 0x2B, 0x34, 0x33, 0x43, 0x3B, 0x42, 0x4B, 0x3A,
    0x31, 0x44, 0x4D, 0x15, 0x2D, 0x1B, 0x2C, 0x3C, 0x2A, 0x1D, 0x22, 0x35, 0x1A)))
CODE.update(zip("1234567890-=[]\\;'`,./ ", (0x16, 0x1E, 0x26, 0x25, 0x2E, 0x36, 0x3D, 0x3E, 0x46, 0x45, 0x4E, 0x55, 0x54, 0x5B,
    0x5D, 0x4C, 0x52, 0x0E, 0x41, 0x49, 0x4A, 0x29)))
SHIFTED = dict(zip('!@#$%^&*()_+{}|:"~<>?', "1234567890-=[]\\;'`,./"))
E0 = 0xE000                                            # these have the prefix E0
NAMED = {"Enter": 0x5A, "Tab": 0x0D, "Esc": 0x76, "BS": 0x66, "Space": 0x29, "Up": E0 | 0x75, "Down": E0 | 0x72,
    "Left": E0 | 0x6B, "Right": E0 | 0x74, "Home": E0 | 0x6C, "End": E0 | 0x69, "PgUp": E0 | 0x7D, "PgDn": E0 | 0x7A,
    "Ins": E0 | 0x70, "Del": E0 | 0x71, "F1": 0x05, "F2": 0x06, "F3": 0x04, "F4": 0x0C, "F5": 0x03, "F6": 0x0B, "F7": 0x83,
    "F8": 0x0A, "F9": 0x01, "F10": 0x09, "F11": 0x78, "F12": 0x07}
HELD = {"S": 0x12, "C": 0x14, "A": 0x11}               # left shift, control, alt
PLAIN = {"\r": "Enter", "\n": "Enter", "\t": "Tab", "\x7f": "BS", "\x08": "BS", "\x1b": "Esc"}
# what terminals send for the keys that are no characters
ESCAPES = {"[A": "Up", "[B": "Down", "[C": "Right", "[D": "Left", "OA": "Up", "OB": "Down", "OC": "Right", "OD": "Left",
    "[H": "Home", "[F": "End", "OH": "Home", "OF": "End", "[1~": "Home", "[4~": "End", "[2~": "Ins", "[3~": "Del",
    "[5~": "PgUp", "[6~": "PgDn", "OP": "F1", "OQ": "F2", "OR": "F3", "OS": "F4", "[15~": "F5", "[17~": "F6", "[18~": "F7",
    "[19~": "F8", "[20~": "F9", "[21~": "F10", "[23~": "F11", "[24~": "F12"}


def press(code, held=""):
    """The bytes of one key pressed and let go, with other keys held down around it."""
    prefix = [0xE0] if code & E0 else []
    code &= 0xFF
    down = [HELD[h] for h in held]
    return down + prefix + [code] + prefix + [0xF0, code] + [b for h in reversed(down) for b in (0xF0, h)]


def character(c, held=""):
    if c in PLAIN:
        return press(NAMED[PLAIN[c]], held)
    if "\x01" <= c <= "\x1a":                           # Ctrl with a letter
        return press(CODE[chr(ord(c) + 96)], held + "C")
    if c in SHIFTED:
        return press(CODE[SHIFTED[c]], held + "S")
    if c.isascii() and c.isupper():
        return press(CODE[c.lower()], held + "S")
    return press(CODE[c], held) if c in CODE else []


def script(text):
    """The keys of --type, a list of bytes for each."""
    text = text.replace("\\n", "\n").replace("\\t", "\t").replace("\\e", "\x1b")
    keys, at = [], 0
    while at < len(text):
        name = re.compile(r"<((?:[SCA]-)*)(\w+)>").match(text, at)
        if name and (name[2] in NAMED or name[2] in CODE):
            keys.append(press(NAMED.get(name[2]) or CODE[name[2]], name[1].replace("-", "")))
            at = name.end()
        else:
            keys.append(character(text[at]))
            at += 1
    return keys


def typed(data):
    """The keys of what a terminal sent at once, a list of bytes for each."""
    text, keys, at = data.decode("latin-1"), [], 0
    while at < len(text):
        found = next((e for e in ESCAPES if text.startswith("\x1b" + e, at)), None)
        if found:
            keys.append(press(NAMED[ESCAPES[found]]))
            at += 1 + len(found)
        elif text[at] == "\x1b" and at + 1 < len(text):
            keys.append(character(text[at + 1], "A"))   # Alt with a key
            at += 2
        else:
            keys.append(character(text[at]))
            at += 1
    return keys


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--port", default="/dev/ttyUSB0")
    p.add_argument("--type", metavar="KEYS")
    p.add_argument("--for", dest="seconds", type=float)
    p.add_argument("--log", metavar="FILE")
    p.add_argument("--keys-file", metavar="FILE")
    args = p.parse_args()

    if args.keys_file:
        with open(args.keys_file, "w") as f:
            for key in script(args.type or ""):
                for i, byte in enumerate(key):
                    f.write(f"{1 if i else 5} {byte:02x}\n")
        return

    port = os.open(args.port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    tty.setraw(port)
    mode = termios.tcgetattr(port)
    mode[2] = (mode[2] | termios.CLOCAL | termios.CREAD) & ~(termios.HUPCL | termios.CRTSCTS | termios.CSTOPB)
    mode[4] = mode[5] = termios.B115200
    termios.tcsetattr(port, termios.TCSANOW, mode)
    termios.tcflush(port, termios.TCIFLUSH)
    log = open(args.log, "ab", buffering=0) if args.log else None
    waiting = [b for key in script(args.type) for b in key] if args.type else []
    keyboard = sys.stdin.fileno() if args.type is None and sys.stdin.isatty() else None
    before = termios.tcgetattr(keyboard) if keyboard is not None else None
    end = time.monotonic() + args.seconds if args.seconds else None
    if keyboard is not None:
        print("Ctrl-] ends.", flush=True)
        tty.setraw(keyboard)
    try:
        while end is None or time.monotonic() < end:
            ready, _, _ = select.select([port] + ([keyboard] if before else []), [], [], 0.002 if waiting else 0.1)
            if port in ready:
                data = os.read(port, 4096)
                if log:
                    log.write(data)
                shown = data.decode("latin-1")
                sys.stdout.write(re.sub(r"\r?\n", "\r\n", shown) if before else shown)
                sys.stdout.flush()
            if keyboard in ready:
                data = os.read(keyboard, 64)
                if b"\x1d" in data:
                    break
                waiting += [b for key in typed(data) for b in key]
            if waiting:                                # a keyboard's pace: about a byte a millisecond
                os.write(port, bytes([waiting.pop(0)]))
                time.sleep(0.0015)
    except KeyboardInterrupt:
        pass
    finally:
        if before:
            termios.tcsetattr(keyboard, termios.TCSADRAIN, before)
        os.close(port)


if __name__ == "__main__":
    main()
