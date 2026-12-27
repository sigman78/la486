#!/usr/bin/env python3
"""Write down what dos/usblog.S (USBLOG.COM, resident in the PC's DOS) says about the USB keyboard port, with the time.
    tools/usblog.py [--for SECONDS] [--raw]      --raw: whatever else comes over the serial port as well"""
import argparse, os, re, select, termios, time, tty
STATE = {0: "nothing attached", 1: "full speed refused", 2: "bus reset", 3: "wait after reset", 4: "reads device", 5: "sets address", 6: "sets address", 8: "reads configuration",
         9: "sets configuration", 10: "boot protocol", 11: "sets idle", 12: "RUNNING", 13: "sends LEDs", 14: "not usable", 15: "failed, retries"}
p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("--port", default="/dev/ttyUSB0"); p.add_argument("--for", dest="seconds", type=float, default=1e9); p.add_argument("--raw", action="store_true")
a = p.parse_args()
f = os.open(a.port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK); tty.setraw(f)
t = termios.tcgetattr(f); t[4] = t[5] = termios.B115200; termios.tcsetattr(f, termios.TCSANOW, t)
text, end, state, keys, pressed = b"", time.time() + a.seconds, None, None, None
while time.time() < end:
    if not select.select([f], [], [], 0.5)[0]:
        continue
    text += os.read(f, 4096)
    text = re.sub(rb"\|[0-9a-f]{2}\||\[[0-9a-f]{2}\]|\{[0-9a-f]{2}\}|\([0-9a-f]{2}\)", b"", text) if not a.raw else text
    now = time.strftime("%H:%M:%S") + f".{int(time.time() * 10) % 10}"
    while m := re.search(rb"<U([0-9A-F]{4})([0-9A-F]{8})([0-9A-F]{2})>", text):
        w = int(m[2], 16); s = (w >> 25 & 31, w >> 16 & 63, w >> 8 & 3, w & 255, w >> 14 & 3)     # state, errors, type, losses, the wires
        if int(m[3], 16) != keys:
            keys, pressed = int(m[3], 16), time.time() if keys is not None else None
        if s != state:
            print(f"{now} tick {m[1].decode()}: {STATE.get(s[0], s[0])}, device type {s[2]}, {s[1]} errors, lost {s[3]} times, {keys} keys so far" + (f", D+ {s[4] >> 1} D- {s[4] & 1}" if s[0] == 0 else "") + (f", the last one {time.time() - pressed:.1f} s ago" if pressed else ""), flush=True)
        elif keys % 16 == 0:
            print(f"{now} tick {m[1].decode()}: {keys} keys", flush=True)
        state = s
        text = text[m.end():]
    if a.raw and text and b"<U" not in text:
        print(now, text, flush=True); text = b""
    text = text[-200:]
