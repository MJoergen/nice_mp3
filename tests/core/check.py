#!/usr/bin/env python3
"""Checks the samples that the sample player played in the test of the
core, the file of niceemu's --pcm-wav, against those of the WAV files.

Usage: check.py PLAYED.WAV

play.bas plays, in this order: S16.WAV whole, M8.WAV at volume 7,
S16.WAV from second 2, and M8.WAV whole with a pause. The samples that
are 0 on both channels are left out on both sides, as an underrun, the
time between two tracks, and a pause may add them; then the two must be
the same, sample for sample.
"""

import struct
import sys

import card


def played(path: str) -> tuple[int, list[tuple[int, int]]]:
    """The rate and the frames of a WAV file of 16-bit stereo."""
    with open(path, "rb") as f:
        b = f.read()
    rate = struct.unpack_from("<I", b, 24)[0]
    i = 12
    while b[i:i + 4] != b"data":
        i += 8 + struct.unpack_from("<I", b, i + 4)[0]
    n = struct.unpack_from("<I", b, i + 4)[0]
    data = b[i + 8:i + 8 + n]
    return rate, [struct.unpack_from("<hh", data, j) for j in range(0, len(data) - 3, 4)]


def scaled(v: int, gain: int) -> int:
    return (v * gain) >> 15


def expected() -> list[tuple[int, int]]:
    s16 = card.s16_samples()
    m8 = [(v - 128) * 256 for v in card.m8_samples()]
    out = list(s16)
    out += [(scaled(v, 2195), scaled(v, 2195)) for v in m8]
    out += s16[2 * card.RATE:]
    out += [(v, v) for v in m8]
    return out


def main() -> int:
    rate, got = played(sys.argv[1])
    want = expected()
    if rate != card.RATE:
        print(f"FAIL core samples: the rate is {rate}, not {card.RATE}")
        return 1
    g = [f for f in got if f != (0, 0)]
    w = [f for f in want if f != (0, 0)]
    for i, (a, b) in enumerate(zip(g, w)):
        if a != b:
            print(f"FAIL core samples: sample {i} is {a}, not {b}")
            return 1
    if len(g) != len(w):
        print(f"FAIL core samples: {len(g)} samples, not {len(w)}")
        return 1
    print(f"PASS core samples: {len(w)} samples, and {len(got) - len(g)} of silence")
    return 0


if __name__ == "__main__":
    sys.exit(main())
