#!/usr/bin/env python3
"""Pair and list Bluetooth keyboards, mice and gamepads of the ESP32-C6 on the board (docs/bluetooth.md). The PC needs no keyboard for it.

    tools/ble.py                      the paired devices
    tools/ble.py pair keyboard        put the keyboard into pairing mode; also: mouse, pad
    tools/ble.py scan                 what is in pairing mode nearby, with letters;  tools/ble.py pair B  takes one of them
    tools/ble.py forget 2             or: forget all
    tools/ble.py speed 5              the mouse's speed, 1 to 7
    tools/ble.py pad keys             the gamepad is keys for the PC; pad joystick: a joystick
    tools/ble.py watch                every report as it arrives; Ctrl-C ends, or --for SECONDS
    --port /dev/ttyACM0               straight to the C6's own USB port instead of the board's cable at US1

Over the board's cable a line for the C6 goes out as F8h, text, 00h, and the answer has bit 7 set in every byte. The C6's own port takes and gives
plain text; lines with # are its log (-v shows them). It is known by its USB ID, 303A:1001.
An answer ends with a line "." or "!reason"; the exit code is 0 or 1. Standard library only.
"""
import argparse, fcntl, os, select, signal, sys, termios, time, tty

NAME = "la486 Bluetooth receiver"


class Failed(Exception):
    pass


def usb_id(port):
    """'303a:1001' or None"""
    path = os.path.realpath(f"/sys/class/tty/{os.path.basename(os.path.realpath(port))}/device")
    while len(path) > 1:
        try:
            return ":".join(open(f"{path}/{name}").read().strip() for name in ("idVendor", "idProduct"))
        except OSError:
            path = os.path.dirname(path)


class C6:
    def __init__(self, port, direct, verbose=False):
        self.direct, self.verbose, self.heard = direct, verbose, b""
        try:
            self.f = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        except OSError as e:
            raise Failed(f"{port}: {e.strerror}")
        try:
            fcntl.flock(self.f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise Failed(f"{port} is in use by another tools/ble.py")
        tty.setraw(self.f)
        t = termios.tcgetattr(self.f)
        t[2] = (t[2] | termios.CLOCAL | termios.CREAD) & ~(termios.HUPCL | termios.CRTSCTS | termios.CSTOPB)
        t[4] = t[5] = termios.B115200
        termios.tcsetattr(self.f, termios.TCSANOW, t)

    def send(self, line):
        text = line.encode("ascii", "replace")
        os.write(self.f, text + b"\r" if self.direct else b"\xF8" + text + b"\0")

    def line(self, seconds, until=None):
        """The next line of text; None after a silence, or at the time `until`. A 00h says that the C6 is still at work."""
        end = time.monotonic() + seconds
        while True:
            while b"\n" in self.heard:
                line, self.heard = self.heard.split(b"\n", 1)
                line = line.decode("ascii", "replace").strip("\r\0")
                if not line.startswith("# "):
                    return line
                if self.verbose:
                    print(line, file=sys.stderr, flush=True)
            left = (min(end, until) if until else end) - time.monotonic()
            if left <= 0:
                return None
            if select.select([self.f], [], [], left)[0]:
                try:
                    got = os.read(self.f, 4096)
                except BlockingIOError:                                     # another program was faster
                    continue
                except OSError:
                    raise Failed("the port is gone")
                if not self.direct:
                    got = bytes(b & 0x7F for b in got if b & 0x80)          # the rest is the PC's debug output
                if got:
                    end = time.monotonic() + seconds
                self.heard += got.replace(b"\0", b"")

    def greet(self):
        """Nothing else is sent before this has been answered: an older bitstream would type it."""
        self.send("")
        known = False
        while (line := self.line(1.5)) is not None:
            known |= line.startswith(NAME)
            if known and line == ".":
                return
        if self.direct:
            raise Failed("no answer: is the firmware of firmware/ble on this ESP32-C6?")
        raise Failed("no answer. Does the bitstream have the Bluetooth receiver, is the C6 plugged in, with the firmware of firmware/ble? "
                     "Or does a program have the serial port (tools/send.py)?")

    def ask(self, line, seconds=None):
        """Prints the answer: True if it went well."""
        self.send(line)
        end = time.monotonic() + seconds if seconds else None
        stopped = False
        while True:
            try:
                answer = self.line(3.0, None if stopped else end)
                if answer is None and end and not stopped and time.monotonic() >= end:
                    raise KeyboardInterrupt
            except KeyboardInterrupt:
                if stopped:
                    raise
                stopped = True
                self.send("STOP")
                continue
            if answer is None:
                raise Failed("the C6 has gone silent")
            if answer == ".":
                return True
            if answer.startswith("!"):
                print(answer[1:], file=sys.stderr, flush=True)
                return False
            print(answer, flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", nargs="*", default=["list"])
    p.add_argument("--port", default="/dev/ttyUSB0")
    p.add_argument("--direct", action="store_true", help="the port is the C6's own, whatever its USB ID says")
    p.add_argument("--for", dest="seconds", type=float, help="send STOP after so many seconds")
    p.add_argument("-v", "--verbose", action="store_true", help="show the C6's log")
    args = p.parse_args()
    signal.signal(signal.SIGTERM, signal.default_int_handler)      # ended from outside: STOP is sent as after Ctrl-C
    try:
        c6 = C6(args.port, args.direct or usb_id(args.port) == "303a:1001", args.verbose)
        c6.greet()
        return 0 if c6.ask(" ".join(args.command), args.seconds) else 1
    except Failed as e:
        print(e, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 1


if __name__ == "__main__":
    sys.exit(main())
