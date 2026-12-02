#!/usr/bin/env python3
"""Writes src/decoder/mp3tab.h, the fixed-point tables of the decoder.

The tables that need x^(4/3) and 2^(k/4) are computed here, in double
precision, so that the decoder has no floating point. The constants of
the transforms are in mp3dec.c itself, as Q31(c), which the compiler
folds to integers.

Usage: tools/mktables.py > src/decoder/mp3tab.h
"""

import sys


def rnd(x: float) -> int:
    """Round to the nearest integer, halves away from zero."""
    return int(x + 0.5) if x >= 0 else -int(-x + 0.5)


def row(values: list[int], per_line: int = 8) -> str:
    lines = []
    for i in range(0, len(values), per_line):
        lines.append("    " + ", ".join(str(v) for v in values[i:i + per_line]) + ",")
    return "\n".join(lines)


def main() -> None:
    out = sys.stdout
    out.write("/* mp3tab.h: written by tools/mktables.py. Do not edit. */\n\n")

    # x^(4/3) in Q25 for x = 0..15, negative for the first 16 entries, as
    # minimp3's g_pow43: entry 16 + x - 16*sign is sign*x^(4/3).
    small = [-rnd(x ** (4 / 3) * 2 ** 25) for x in range(16)]
    small += [rnd(x ** (4 / 3) * 2 ** 25) for x in range(16)]
    assert max(abs(v) for v in small) < 2 ** 31
    out.write("/* sign*x^(4/3) in Q25: entry 16 + x for +x, entry x for -x. */\n")
    out.write("static const int32_t g_pow43_q25[32] = {\n" + row(small) + "\n};\n\n")

    # x^(4/3) in Q13 for x = 0..256: the large values, and the points that
    # x >= 256 interpolates between.
    big = [rnd(x ** (4 / 3) * 2 ** 13) for x in range(257)]
    out.write("/* x^(4/3) in Q13, x = 0..256. */\n")
    out.write("static const int32_t g_pow43_q13[257] = {\n" + row(big) + "\n};\n\n")

    # 2^(r/4) in Q30, r = 0..3: the fraction of a scale factor's exponent.
    frac = [rnd(2 ** (r / 4) * 2 ** 30) for r in range(4)]
    out.write("/* 2^(r/4) in Q30. */\n")
    out.write("static const int32_t g_pow2q_q30[4] = { " + ", ".join(map(str, frac)) + " };\n\n")

    # 2^(-r/4) in Q30, r = 0..3: the gains of MPEG-2 intensity stereo.
    nfrac = [min(rnd(2 ** (-r / 4) * 2 ** 30), 2 ** 31 - 1) for r in range(4)]
    out.write("/* 2^(-r/4) in Q30. */\n")
    out.write("static const int32_t g_pow2nq_q30[4] = { " + ", ".join(map(str, nfrac)) + " };\n")


if __name__ == "__main__":
    main()
