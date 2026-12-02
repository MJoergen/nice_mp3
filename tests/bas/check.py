#!/usr/bin/env python3
"""Checks the samples of the test play of MP3.BAS: A.wav and B.wav of
Tones, whole and in order, as the sample player played them, the file
of niceemu's --pcm-wav.

Usage: check.py PLAYED.WAV

The samples that are 0 on both channels are left out on both sides, as
the time between the tracks adds them, and B.wav has some.
"""

import struct
import sys

import card


def data(b: bytes) -> bytes:
    """The bytes of the data chunk of a WAV file."""
    i = 12
    while b[i:i + 4] != b"data":
        i += 8 + struct.unpack_from("<I", b, i + 4)[0]
    n = struct.unpack_from("<I", b, i + 4)[0]
    return b[i + 8:i + 8 + n]


def main() -> int:
    files = card.files()
    a = data(files["MUSIC/Tones/A.wav"])
    b = data(files["MUSIC/Tones/B.wav"])
    want = [struct.unpack_from("<hh", a, j) for j in range(0, len(a), 4)]
    want += [((v - 128) * 256, (v - 128) * 256) for v in b]
    with open(sys.argv[1], "rb") as f:
        got_bytes = data(f.read())
    got = [struct.unpack_from("<hh", got_bytes, j) for j in range(0, len(got_bytes) - 3, 4)]
    g = [x for x in got if x != (0, 0)]
    w = [x for x in want if x != (0, 0)]
    if g != w:
        n = next((i for i, (x, y) in enumerate(zip(g, w)) if x != y), min(len(g), len(w)))
        print(f"FAIL bas play samples: {len(g)} played, {len(w)} expected, the first difference at {n}")
        return 1
    print(f"PASS bas play samples: {len(w)} samples, and {len(got) - len(g)} of silence")
    return 0


if __name__ == "__main__":
    sys.exit(main())
