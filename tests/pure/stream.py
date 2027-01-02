#!/usr/bin/env python3
"""Plays a stream with the player in BASIC, under the ROM in niceemu at the
board's speed, and checks that the samples are the C decoder's, with no
underrun.

Usage: stream.py NICEEMU ROM FRAMES PROG.bas STREAM

PROG.bas is mkbasic.py's program with stream.bas, and FRAMES the host build
of proto/frames.c. mkfs.fat and mtools make the card.
"""

import os
import subprocess
import sys
import tempfile

RATE, STEPS = "50000000", "3000000000"


def main() -> int:
    emu, rom, frames, prog, stream = sys.argv[1:]
    name = os.path.basename(stream)
    with tempfile.TemporaryDirectory() as d:
        img, keys, wav, ref = (os.path.join(d, n) for n in ("card.img", "keys", "wav", "ref"))
        with open(img, "wb") as f:
            f.truncate(64 << 20)
        subprocess.run(["mkfs.fat", "-F", "32", "-s", "1", img], check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["mmd", "-i", img, "::NICE"], check=True)
        subprocess.run(["mcopy", "-i", img, prog, "::NICE/T.BAS"], check=True)
        subprocess.run(["mcopy", "-i", img, stream, "::NICE/T.MP3"], check=True)
        with open(keys, "w", encoding="ascii") as k:
            k.write('RUN "T"\r')
        subprocess.run([frames, stream, ref], check=True)
        run = subprocess.run([emu, "-n", STEPS, "--step-rate", RATE, "-i", keys, "--sd0", img,
                              "--pcm-wav", wav, rom], capture_output=True, text=True, errors="replace")
        with open(ref, "rb") as f:
            want = f.read()
        got = b""
        if os.path.exists(wav):
            with open(wav, "rb") as f:
                got = f.read()[44:]
    if "END-1 UNDERRUNS0" not in run.stdout:
        print(f"FAIL pure {name}:\n{run.stdout[-600:]}")
        return 1
    # niceemu plays a few samples of silence between the end and the halt
    if not want or got[:len(want)] != want or any(got[len(want):]):
        bad = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
        print(f"FAIL pure {name}: {len(got) // 4} samples of {len(want) // 4}, the first other at {bad // 4}")
        return 1
    print(f"PASS pure {name}: {len(want) // 4} samples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
