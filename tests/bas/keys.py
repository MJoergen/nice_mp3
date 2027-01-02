#!/usr/bin/env python3
"""Writes the console input of a test of MP3.BAS from its key script.

Usage: keys.py SCRIPT OUT [START]

niceemu gives the program every byte of its input at once. BASIC takes
one byte into its 31 keys typed ahead every 64 statements, and drops
those that come while the 31 wait. So each key of the script is
followed by PAD bytes of CTRL-A, which MP3.BAS takes as no key: a long
piece of work then drops only those. A script is words, with # for a
remark to the end of the line:

  up down left right home pgup pgdn   the cursor keys, CLR/HOME, and the
                                      pages, as the MEGA65 sends them
  ret del space                       RETURN, INST/DEL, and SPACE
  wait:N                              N bytes of CTRL-A more, about 10 ms
                                      of niceemu's time each
  halt                                CTRL-X, which halts in MP3.CFG's
                                      TEST mode, so the screen is shown
  any other word                      its characters, one key each

The input starts with RUN "MP3" and START bytes of padding for the
start, 600 without it.
"""

import sys

PAD = 150
START = 600
NAMED = {"up": b"\x1b[A", "down": b"\x1b[B", "right": b"\x1b[C", "left": b"\x1b[D",
         "home": b"\x1b[H", "pgup": b"\x1b[5~", "pgdn": b"\x1b[6~",
         "ret": b"\r", "del": b"\x7f", "space": b" ", "halt": b"\x18"}
FILL = b"\x01"


def main() -> int:
    out = b'RUN "MP3"\r' + FILL * (int(sys.argv[3]) if len(sys.argv) > 3 else START)
    with open(sys.argv[1]) as f:
        for line in f:
            for word in line.split("#")[0].split():
                if word.startswith("wait:"):
                    out += FILL * int(word[5:])
                elif word in NAMED:
                    out += NAMED[word] + FILL * PAD
                else:
                    for ch in word:
                        out += ch.encode() + FILL * PAD
    with open(sys.argv[2], "wb") as f:
        f.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
