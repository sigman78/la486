#!/usr/bin/env python3
"""Read the USB recorder (rtl/test/usb_test.sv, synth/usb_test.sh): what a device on US2 does, in plain words.

    tools/usb_test.py [--for 10] [--send r|w]     r: start the host anew; w: the same after 3 seconds
"""
import argparse, os, re, select, sys, termios, time, tty

STATES = {0: "nothing attached", 1: "full speed refused", 2: "bus reset", 3: "wait after the reset", 4: "read the device descriptor",
          5: "set the address", 6: "wait for the address", 8: "read the configuration", 9: "set the configuration",
          10: "ask for the boot protocol", 11: "set idle", 12: "RUNNING", 13: "set the LEDs", 14: "not usable", 15: "failed, will retry"}
RESULTS = ["ACK", "NAK", "STALL", "data", "NO ANSWER", "BROKEN PACKET"]
WIRES = {0: "both low", 1: "D- high", 2: "D+ high (idle, full speed)", 3: "both high"}


def words(line):
    at, kind, data = int(line[:6], 16), int(line[6], 16), int(line[8:], 16)
    if kind == 1:
        text = f"HOST: {STATES.get(data >> 3, data >> 3)}" + (f", {'full' if data & 4 else 'low'} speed" if data >> 3 > 1 else "") + \
               (f", device type {data & 3}" if data & 3 else "")
    elif kind == 2:
        what = ["SETUP", "IN", "OUT", "SOF"][data >> 36 & 3]
        text = f"  {what} address {data >> 28 & 127} endpoint {data >> 24 & 15}: " + \
               f"{RESULTS[min(data >> 16 & 7, 5)]}" + (f", {data >> 8 & 127} bytes" if data >> 16 & 7 == 3 else "") + \
               (f" (PID {data & 255:02x})" if data >> 16 & 7 == 5 else "")
    elif kind == 3:
        text = "      " + data.to_bytes(8, "little").hex(" ")
    elif kind == 4:
        text = f"    wires: {'we drive, ' if data & 4 else ''}{WIRES[data & 3]}"
    elif kind == 5:
        text = f"alive: {STATES.get(data >> 3 & 31)}; wires {WIRES[data >> 8 & 3]}; D+ changed {data >> 32 & 0xFFFF} times, D- {data >> 16 & 0xFFFF}"
    elif kind == 6:
        t = [data >> s & 0xFFFF for s in (48, 32, 16, 0)]
        text = "    falls in (ns): " + ", ".join(f"{n} {'never' if v == 0xFFFF else round(v * 1000 / 48)}" for n, v in zip(
            ("D+ weak pull-down", "D- weak", "D+ board resistor", "D- board resistor"), t))
    elif kind == 7:
        t = [data >> s & 0xFFFF for s in (16, 0)]
        text = "    rises in (ns): " + ", ".join(f"{n} {'never' if v == 0xFFFF else round(v * 1000 / 48)}" for n, v in zip(("D+", "D-"), t))
    else:
        text = line
    return at, text


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--port", default="/dev/ttyUSB0")
    p.add_argument("--for", dest="seconds", type=float, default=10)
    p.add_argument("--send")
    p.add_argument("--file", help="read this instead of the board")
    a = p.parse_args()
    if a.file:
        for l in open(a.file):
            if re.fullmatch(r"[0-9a-f]{24}", l.strip()):
                at, text = words(l.strip()); print(f"{at / 1000:10.3f} ms  {text}")
        return
    f = os.open(a.port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    tty.setraw(f)
    t = termios.tcgetattr(f)
    t[4] = t[5] = termios.B921600
    termios.tcsetattr(f, termios.TCSANOW, t)
    if a.send:
        termios.tcflush(f, termios.TCIOFLUSH); os.write(f, a.send.encode())
    end, rest = time.time() + a.seconds, b""
    while time.time() < end:
        if not select.select([f], [], [], 0.05)[0]:
            continue
        rest += os.read(f, 4096)
        *lines, rest = rest.split(b"\n")
        for l in lines:
            l = l.decode("latin-1").strip()
            if re.fullmatch(r"[0-9a-f]{24}", l):
                at, text = words(l)
                print(f"{time.strftime('%T')} {at / 1000:10.3f} ms  {text}", flush=True)
            elif l:
                print("  ?", l, flush=True)


if __name__ == "__main__":
    main()
