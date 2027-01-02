#!/usr/bin/env python3
"""mkbastab.py: writes mp3tab.bas, the tables of mp3dec.bas as READ and DATA,
from the headers of the C decoder, src/decoder.

HUF% is minimp3's tabs with each node, an entry below 0, as -(8 * place +
bits), where place counts from the start of HUF% and not of its table, so
that the decoder adds no base.
"""

import os
import re
from typing import Dict, List

DEC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "decoder")


def arrays(text: str) -> Dict[str, List[int]]:
    r: Dict[str, List[int]] = {}
    for m in re.finditer(r"(\w+)\[[^=;]*\]\s*=\s*\{(.*?)\};", text, re.S):
        body = re.sub(r"/\*.*?\*/", "", m[2], flags=re.S)
        if "(" not in body and re.fullmatch(r"[-\d\s,{}]*", body):
            r[m[1]] = [int(x) for x in re.findall(r"-?\d+", body)]
    return r


def read(name: str) -> str:
    with open(os.path.join(DEC, name), encoding="utf-8") as f:
        return f.read()


def rows(x: List[int]) -> List[int]:
    """8 rows of 40, each up to its 0 in x: C fills the rest with 0."""
    r: List[int] = []
    row: List[int] = []
    for v in x:
        row.append(v)
        if v == 0:
            r += row + [0] * (40 - len(row))
            row = []
    return r


def q31(x: float) -> int:
    return min(round(x * 2 ** 31), 0x7FFFFFFF)


def q30(x: float) -> int:
    return int(x * 2 ** 30 + 0.5)


def main() -> None:
    huff, tab, dec = arrays(read("huffman.h")), arrays(read("mp3tab.h")), arrays(read("mp3dec.c"))
    tabs, index = huff["tabs"], huff["tabindex"]
    starts = sorted(set(index))
    nodes = []
    for i, x in enumerate(tabs):
        base = max(s for s in starts if s <= i)
        nodes.append(-(8 * (base - (x >> 3)) + (x & 7)) if x < 0 else x)
    pow43 = tab["g_pow43_q25"]
    window = [int(x) * 16384 for x in re.findall(r"W\((-?\d+)\)", re.search(
        r"g_win\[\] = \{(.*?)\};", read("mp3dec.c"), re.S)[1])]  # type: ignore[index]
    half = dec["halfrate"]
    long1 = [0.99904822, 0.99144486, 0.97629601, 0.95371695, 0.92387953, 0.88701083, 0.84339145, 0.79335334, 0.73727734,
             0.04361938, 0.13052619, 0.21643961, 0.30070580, 0.38268343, 0.46174861, 0.53729961, 0.60876143, 0.67559021]
    long3 = [1, 1, 1, 1, 1, 1, 0.99144486, 0.92387953, 0.79335334,
             0, 0, 0, 0, 0, 0, 0.13052619, 0.38268343, 0.60876143]
    pan = [0, 0.21132487, 0.36602540, 0.5, 0.63397460, 0.78867513, 1]
    both = [(a, pan[6 - i]) for i, a in enumerate(pan)]
    tables = [
        ("HUF%", nodes, "the Huffman codes"),
        ("HTB%", index, "the place of each table in HUF%"),
        ("HLB%", huff["g_linbits"], "its linbits"),
        ("QUA%", huff["tab32"] + huff["tab33"], "the codes of count1, table 0 and then 1 at 28"),
        ("SFB%", dec["g_scf_long"] + rows(dec["g_scf_short"]) + rows(dec["g_scf_mixed"]),
         "the bands: 8 rows of 23, of 40 from 184, and of 40 from 504"),
        ("PAR%", dec["g_scf_partitions"], "the parts of the scale factors"),
        ("SCD%", dec["g_scfc_decode"], "their sizes in MPEG-1"),
        ("SMD%", dec["g_mod"], "and in MPEG-2"),
        ("PRE%", dec["g_preamp"], "preflag's scale factors, from band 11"),
        ("BRT%", half[0:15] + half[45:60], "half the kbit/s of Layer III: MPEG-2, and MPEG-1 from 15"),
        ("P25%", pow43[16:] + pow43[:16], "x^(4/3) in Q25, and its negative at 16 + x"),
        ("P13%", tab["g_pow43_q13"], "x^(4/3) in Q13"),
        ("CBR%", [[1073741824, 1352829926, 1704458901][4 * s % 3] for s in range(8)],
         "2^(4s/3) as 2^CBE%(s) times this in Q30"),
        ("CBE%", [4 * s // 3 for s in range(8)], ""),
        ("P2Q%", tab["g_pow2q_q30"], "2^(r/4) in Q30"),
        ("P2N%", tab["g_pow2nq_q30"], "2^(-r/4) in Q30"),
        ("PAN%", [q30(x) for p in both for x in p] + [q30(x * 1.41421356) for p in both for x in p],
         "intensity stereo's scales in Q30, and with mid/side from 14"),
        ("MDW%", [q31(x) for x in long1 + long3], "the windows of the IMDCT in Q31"),
        ("WIN%", window, "the window of the synthesis, times 2^14"),
    ]
    print("REM mp3tab.bas: the tables of mp3dec.bas, written by mkbastab.py")
    for name, values, what in tables:
        if what:
            print(f"REM {name}: {what}")
        print(f"DIM {name}({len(values) - 1})")
        print(f"FOR I% = 0 TO {len(values) - 1}: READ {name}(I%): NEXT I%")
        for i in range(0, len(values), 12):
            print("DATA " + ", ".join(map(str, values[i:i + 12])))


if __name__ == "__main__":
    main()
