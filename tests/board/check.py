#!/usr/bin/env python3
"""Checks what board.bas printed on the board: every file played to its
end, -1, with no underrun, in about its length, and NONE.MP3 is not
there. Prints the lines, and PASS or FAIL.

Usage: nicemon.py run ... --bas board.bas | check.py
"""

import re
import sys

# The seconds of each file, and of N128.MP3 from second 15.
LENGTH = {"SIN.MP3": 8.3, "HE44.MP3": 10.7, "M2.MP3": 10.1, "N320.MP3": 20.0,
          "N128.MP3": 20.0, "S16.WAV": 10.0}


def main() -> int:
    text = sys.stdin.read().replace("\r", "")
    sys.stdout.write(text)
    fails = []
    lines = [l for l in text.split("\n") if re.match(r"^[A-Z0-9]+\.(MP3|WAV) RATE", l)]
    seen = {}
    for line in lines:
        name = line.split()[0]
        m = re.search(r"END\s*(-?\d+)\s+SECONDS\s*([\d.]+)\s+UNDERRUNS\s*(\d+)", line)
        if name == "NONE.MP3":
            if "RATE-21" not in line.replace(" ", ""):
                fails.append(f"{name}: not error -21")
            continue
        if not m:
            fails.append(f"{name}: did not play: {line}")
            continue
        end, secs, under = int(m.group(1)), float(m.group(2)), int(m.group(3))
        want = LENGTH[name] - (15 if "SEEK" in line else 0)
        key = name + (" from 15" if "SEEK" in line else "")
        seen[key] = True
        if end != -1:
            fails.append(f"{key}: ended with {end}")
        if under:
            fails.append(f"{key}: {under} underruns")
        if abs(secs - want) > 1.0:
            fails.append(f"{key}: {secs} s, not about {want}")
    if len(seen) != 7:
        fails.append(f"{7 - len(seen)} files did not print")
    for f in fails:
        print("FAIL board:", f)
    if not fails:
        print("PASS board: every file in real time, with no underrun")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
