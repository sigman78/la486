#!/usr/bin/env python3
"""tools/ble.py against a model of the C6 on a pseudo-terminal: straight, and through a model of the FPGA with debug output in between."""
import os, pty, select, subprocess, sys, threading, time, tty
TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../tools/ble.py")
HELLO = "la486 Bluetooth receiver, version 1\r\n.\r\n"


def model(fd, direct, old, got):
    """old: a bitstream without the receiver, which types everything"""
    line, inside = b"", direct
    def answer(text):
        for c in text.encode():
            os.write(fd, bytes([c]) if direct else bytes([c | 0x80]) + (b"[2f]" if c == 10 else b""))
    if direct:
        os.write(fd, b"# I (12) main: a log line\r\n")
    while True:
        try:
            data = os.read(fd, 100)
        except OSError:
            return
        for b in data:
            if old:
                got.append(b); continue
            if b == 0xF8 and not direct:
                inside, line = True, b""; continue
            if b >= 32:
                if inside: line += bytes([b])
                else: got.append(b)                                      # typed as a key: must not happen
                continue
            word, line, inside = line.decode(), b"", direct
            got.append(word)
            if word == "": answer(HELLO)
            elif word == "list": answer("1  keyboard  connected   80 %   Example\r\n.\r\n")
            elif word == "pair keyboard":
                answer("Put the keyboard into pairing mode.\r\n")
                for _ in range(4): time.sleep(1); answer("\0")           # longer than the tool's patience without a sign
                answer("Type 012345 on the keyboard, then Enter.\r\nPaired: Example, keyboard\r\n.\r\n")
            elif word == "watch":
                answer("1 mouse\r\n")
                while not select.select([fd], [], [], 0.3)[0]: answer("\0")
            elif word == "STOP": answer(".\r\n")
            else: answer("!no\r\n")


def run(name, args, code, out, sent, direct, old=False):
    a, b = pty.openpty()
    tty.setraw(b)
    got = []
    threading.Thread(target=model, args=(a, direct, old, got), daemon=True).start()
    r = subprocess.run([sys.executable, TOOL, "--port", os.ttyname(b)] + (["--direct"] if direct else []) + args, capture_output=True, text=True, timeout=30)
    ok = r.returncode == code and out in r.stdout + r.stderr and "#" not in r.stdout and got == sent
    if not ok:
        print("FAILED", name, r, got)
    return ok


tests = []
for direct in (True, False):
    tests += [("list", [], 0, "80 %", ["", "list"], direct), ("wrong", ["nonsense"], 1, "no", ["", "nonsense"], direct),
              ("pair", ["pair", "keyboard"], 0, "Type 012345", ["", "pair keyboard"], direct),
              ("watch", ["watch", "--for", "1"], 0, "1 mouse", ["", "watch", "STOP"], direct)]
tests.append(("old bitstream", ["list"], 1, "no answer", [0xF8, 0], False, True))
results = [None] * len(tests)
threads = [threading.Thread(target=lambda i=i, t=t: results.__setitem__(i, run(*t))) for i, t in enumerate(tests)]
[t.start() for t in threads]
[t.join() for t in threads]
print("tools/ble.py: passed" if all(results) else "tools/ble.py: FAILED")
sys.exit(not all(results))
