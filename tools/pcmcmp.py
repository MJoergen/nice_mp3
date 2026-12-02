#!/usr/bin/env python3
"""Compares two files of raw 16-bit little-endian samples.

Prints the samples, the largest difference, the RMS of the difference in
steps of 16 bits, and the signal-to-noise ratio in dB, the signal being
the reference. It compares the samples that both have. It exits with 1
when the test has fewer samples than the reference, or more than
--max-extra more (0 by default), and when the SNR is below --min-snr,
the RMS above --max-rms, or the largest difference above --max-diff.

Usage: pcmcmp.py [--min-snr DB] [--max-rms R] [--max-diff N]
                 [--max-extra N] [--name NAME] test.pcm ref.pcm
"""

import argparse
import array
import math
import sys


def read(path: str) -> array.array:  # type: ignore[type-arg]
    a = array.array("h")
    with open(path, "rb") as f:
        a.frombytes(f.read())
    if sys.byteorder != "little":
        a.byteswap()
    return a


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("test")
    p.add_argument("ref")
    p.add_argument("--min-snr", type=float)
    p.add_argument("--max-rms", type=float)
    p.add_argument("--max-diff", type=int)
    p.add_argument("--max-extra", type=int, default=0)
    p.add_argument("--name")
    args = p.parse_args()
    t = read(args.test)
    r = read(args.ref)
    n = min(len(t), len(r))
    sig = 0.0
    err = 0.0
    maxd = 0
    for i in range(n):
        d = t[i] - r[i]
        err += d * d
        sig += r[i] * r[i]
        if abs(d) > maxd:
            maxd = abs(d)
    rms = math.sqrt(err / n) if n else 0.0
    snr = 10 * math.log10(sig / err) if err and sig else math.inf
    name = args.name or args.test
    ok = len(r) <= len(t) <= len(r) + args.max_extra
    if args.min_snr is not None and snr < args.min_snr:
        ok = False
    if args.max_rms is not None and rms > args.max_rms:
        ok = False
    if args.max_diff is not None and maxd > args.max_diff:
        ok = False
    print(f"{'PASS' if ok else 'FAIL'} {name}: {len(t)} samples (ref {len(r)}), "
          f"max diff {maxd}, rms {rms:.3f}, SNR {snr:.1f} dB")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
