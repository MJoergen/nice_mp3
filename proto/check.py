#!/usr/bin/env python3
"""check.py: runs a program of bascomp.py on an MP3 file in niceemu, at the
board's rate, and compares the samples that it plays with frames.c's.

    ./check.py --emu NICEEMU --map MAP --frames FRAMES PROG.bin FILE

It fails on a sample that differs, on an underrun, and on an error of the
program, whose R1 is then 9 for a subscript and 14 for a quantity.
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--emu", required=True)
    p.add_argument("--map", required=True)
    p.add_argument("--frames", required=True)
    p.add_argument("--rate", default="50000000", help="the instructions a second")
    p.add_argument("prog")
    p.add_argument("file")
    a = p.parse_args()
    with open(a.map, encoding="ascii") as f:
        at = {line.split()[1]: line.split()[0] for line in f}
    name = os.path.splitext(os.path.basename(a.file))[0]
    with tempfile.TemporaryDirectory() as d:
        ref, wav = os.path.join(d, "ref"), os.path.join(d, "wav")
        subprocess.run([a.frames, a.file, ref], check=True)
        r = subprocess.run([a.emu, "--input", a.file, "--step-rate", a.rate, "-n", "20000000000",
                            "-d", at["UN%"] + ":1", "-d", at["NF%"] + ":1", "--pcm-wav", wav, a.prog],
                           capture_output=True, text=True, errors="replace", check=False)
        text = r.stdout + r.stderr
        with open(ref, "rb") as f:
            want = f.read()
        with open(wav, "rb") as f:
            got = f.read()[44:]
    steps = re.search(r"Halted \(HALT\) after (\d+) steps", text)
    words = [int(m, 16) for m in re.findall(r"^[0-9a-f]{8}: ([0-9a-f]{8})", text, re.M)]
    if not steps or len(words) != 2 or words[0] or got != want or not want:
        bad = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
        print(f"FAIL {name}: {len(got) // 4} samples of {len(want) // 4}, the first other one {bad // 4}, "
              f"underrun and frames {words}\n" + "\n".join(text.splitlines()[:6]))
        return 1
    print(f"PASS {name}: {len(want) // 4} samples, {words[1]} frames")
    return 0


if __name__ == "__main__":
    sys.exit(main())
