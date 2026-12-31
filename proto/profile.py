#!/usr/bin/env python3
"""profile.py: the cycles of each procedure, for a program that bascomp.py
compiled, by nice_cpu's model of the pipelined core.

    ./profile.py --emu NICEEMU --cycles PIPECYCLES --sym SYM [--frames N]
                 [--skip N] PROG.bin FILE

It traces N frames after the first ones, and prints the instructions and
the cycles of a second of sound, by procedure, and in % of 100 MHz.
"""

import argparse
import importlib.util
import os
import re
import subprocess
import sys
from collections import defaultdict
from typing import Dict


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--emu", required=True)
    p.add_argument("--cycles", required=True, help="nice_cpu's bench/pipecycles.py")
    p.add_argument("--sym", required=True)
    p.add_argument("--frames", type=int, default=2)
    p.add_argument("--skip", type=int, default=20)
    p.add_argument("--total", action="store_true", help="the total alone")
    p.add_argument("prog")
    p.add_argument("file")
    a = p.parse_args()
    sys.path.insert(0, os.path.dirname(os.path.abspath(a.cycles)))
    spec = importlib.util.spec_from_file_location("pipecycles", a.cycles)
    assert spec and spec.loader
    pc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pc)
    names: Dict[int, str] = {}
    tick, ticks = -1, 0
    with open(a.sym, encoding="ascii") as f:
        for line in f:
            place, name = line.split()
            if name == "poll_tick":
                tick = int(place, 16)
            if name.startswith("p_"):
                names[int(place, 16)] = name[2:]
    fill = next(k for k, v in names.items() if v == "FILL")
    end = next(k for k, v in names.items() if v == "end")
    starts = sorted(names)

    # The trace from the first line of the frame a.skip on, for a.frames.
    run = subprocess.Popen([a.emu, "--trace", "--input", a.file, "--step-rate", "50000000", a.prog],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    grep = subprocess.Popen(["awk", f'$1 == "{fill:08x}" {{ n++ }} n > {a.skip + a.frames} {{ exit }} '
                             f'n > {a.skip}'], stdin=run.stdout, stdout=subprocess.PIPE, text=True)
    assert grep.stdout
    trace = f"{a.prog}.trace"
    count: Dict[str, int] = defaultdict(int)
    with open(trace, "w", encoding="ascii") as out:
        now = "MAIN"
        for line in grep.stdout:
            if len(line) < 18 or line[8] != " ":
                continue
            at = int(line[:8], 16)
            if at in names and at != end:
                now = names[at]
            elif at < starts[0]:
                now = "MAIN"
            count[now] += 1
            ticks += at == tick
            out.write(line)
    run.kill()
    ap = pc.parser()
    m = pc.model(ap.parse_args([a.prog]), pc.load_bin(a.prog))
    pc.run_model(m, pc.hazards.trace_lines(trace))
    report = pc.report("x", m)
    got = re.search(r"(\d+) instructions, (\d+) cycles", report)
    assert got, report
    os.remove(trace)
    # The frames' samples a second: 1152 at 44100 Hz, which is what the
    # files of this measurement have.
    scale = 44100 / 1152 / a.frames
    total, cycles = int(got[1]), int(got[2])
    if not a.total:
        for name, n in sorted(count.items(), key=lambda x: -x[1]):
            print(f"  {name:9} {n * scale / 1e6:6.2f}M instructions a second, {100 * n / total:4.1f} %")
        print(f"  poll_tick {ticks * scale:.0f} times a second")
    print(f"{os.path.basename(a.prog)} {os.path.basename(a.file)}: {total * scale / 1e6:.1f}M instructions, "
          f"CPI {cycles / total:.2f}, {cycles * scale / 1e6:.1f}M cycles a second: "
          f"{cycles * scale / 1e6:.0f} % of 100 MHz")


if __name__ == "__main__":
    main()
