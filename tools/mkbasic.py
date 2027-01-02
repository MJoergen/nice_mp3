#!/usr/bin/env python3
"""Writes MP3PURE.BAS, nice_mp3 in BASIC alone: the browser of
src/MP3.BAS, with the player and the decoder of src/basic in place of
MP3CORE.BIN.

Usage: mkbasic.py OUT [TEST.bas]

TEST.bas has lines for a test, which take the place of the browser's main
loop, its lines from 80 to 180.

The browser's first lines, which load the core, give way to START below.
Each call of the core, USR(C + n, ...), becomes one of a procedure of
player.bas. In player.bas, @TABLES is mp3tab.bas without its DATA, which
goes to the end of the program, RESTORE @DATA goes to the first DATA of
src/basic, and @VARIABLES sets every variable of mp3dec.bas to 0.

The program is written as BASIC's LIST shows it with LISTO 7, and SAVE
writes it: indented, with the numbers aligned and an empty line before
each section. It has the numbers that RENUMBER gives. A comment outside
every procedure starts a section, REM ##, whose number is a multiple of
100. make pure-test checks this with BASIC itself.
"""

import os
import re
import sys
from typing import Dict, List

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src")
FIRST = 10000
CALLS = {1: "PROCYOPEN", 2: "PROCYPLAY", 3: "PROCYPAUSE", 4: "PROCYSEEK",
         5: "PROCYVOLUME", 6: "PROCYSTOP"}
# What is in the way of MP3.BAS's lines up to 76. MULH is a function from
# NiceMonMEGA65 V4.2 on, and before that the name of an array.
START = """\
10 REM nice_mp3 in BASIC alone: tools/mkbasic.py made it of src/MP3.BAS,
20 REM the browser, and of src/basic, the player and the decoder
24 REM COMPILE needs MULH, SAR, and GET# of an array, NiceMonMEGA65 V4.2,
25 REM and the sound the sample player of a MEGA65: SAMPLE is an error
26 REM without it, as on the Nexys4DDR
30 VK = 0: FE = 0: EM$ = "": TRAP 9000: VK = MULH(65536, 65536): SAMPLE
35 CLS: OC = SCRCOL(0, 0): REM the user's colors, for the end
40 VN$ = "%s in BASIC": PRINT "nice_mp3 "; VN$; ": one moment ..."
50 PROCSETUP: PROCYINIT
%s
75 PRINT "Words free:"; FRE(0)
80 PROCCFG: PROCFIRST: PROCDRAW: PROCCUR"""


def read(name: str) -> List[str]:
    with open(os.path.join(SRC, name), encoding="ascii") as f:
        return [line for line in f.read().split("\n") if line.strip()]


def call(m: "re.Match[str]") -> str:
    """A call of the core, V = USR(C + n, ...), as one of player.bas."""
    var, n, args = m[1], int(m[2]), m[3] or ""
    if n == 7:
        return f"{var} = YD%"
    if n == 1:
        args = "P$"
    return CALLS[n] + (f"({args})" if args else "") + f": {var} = YC"


def browser(compiled: List[str]) -> List[str]:
    out: List[str] = []
    version = ""
    for line in read("MP3.BAS"):
        number = int(line.split()[0])
        found = re.search(r'VN\$ = "([^"]*)"', line)
        if found:
            version = found[1]
        if number <= 80:
            continue
        if re.search(r"POKE CP \+ I - 1", line):
            continue    # the path, which the core reads from memory
        out.append(re.sub(r"(\w+) = USR\(C \+ (\d)(?:, ([^()]*))?\)", call, line))
        if "DEF FNERR$(R)" in line:
            out += [f'{number + 1}   IF R = -108 THEN = "BASIC opens paths of 80 characters"',
                    f"{number + 2}   IF R = -109 THEN = YE$"]
        if number == 9000:
            out.append('9005 IF VK <> 1 THEN PRINT "nice_mp3 in BASIC needs NiceMonMEGA65 V4.2 or later": END')
            out.append('9006 IF ER = 115 OR ER = 116 THEN PRINT "No sample player: nice_mp3 needs a MEGA65": END')
    text = "\n".join(out)
    for left in ("USR(", "C +", "CP"):
        if re.search(r"(?<![\w$])" + re.escape(left), text):
            sys.exit(f"mkbasic.py: {left} of MP3.BAS is left")
    rows = [f"{60 + i} COMPILE " + ", ".join(compiled[6 * i:6 * i + 6])
            for i in range((len(compiled) + 5) // 6)]
    return (START % (version, "\n".join(rows))).split("\n") + out


def outside(line: str) -> str:
    """The line with its strings blanked, and without a remark or DATA."""
    line = re.sub(r'"[^"]*"', lambda m: " " * len(m[0]), line)
    return re.split(r"\b(?:REM|DATA)\b", line)[0]


def levels(line: str) -> "tuple[int, int]":
    """How many levels of LIST's indent the line closes, before itself and
    in all, as a number of 0 or more, and its change of the level."""
    now = low = 0
    parts = [p.strip() for p in outside(line).split(":")]
    after_if = False
    for n, part in enumerate(parts):
        words = re.findall(r"[A-Z]+", part)
        for w, word in enumerate(words):
            if word == "IF" and w == 0:
                if re.search(r"THEN$", part) and n == len(parts) - 1:
                    now += 1
                else:
                    after_if = True
            elif word in ("FOR", "DO"):
                now += 1
            elif word == "DEF" and (words[1].startswith("PROC") or "=" not in part):
                now += 1
            elif word in ("NEXT", "LOOP", "ENDIF") or word == "ENDPROC" and not after_if:
                if not (word == "NEXT" and w and words[w - 1] == "RESUME"):
                    now -= 1 + (part.count(",") if word == "NEXT" else 0)
            low = min(low, now)
        if n == 0 and part.startswith("="):
            now -= 1
            low = min(low, now)
    if parts[0] == "ELSE":
        low = min(low, -1)
    return -low, now


def sections(lines: List[str]) -> List[str]:
    """The numbered lines with REM ## at the first line of each comment
    that is not indented, so outside every procedure. A REM alone goes, but
    for one inside such a comment."""
    out: List[str] = []
    remark = False
    for line in lines:
        number, text = line.split(" ", 1)
        if text.strip() == "REM" and not remark:
            continue
        heading = text.startswith("REM")
        if heading and not remark and out:
            text = "REM ## " + re.sub(r"^-+ | -+$", "", text[4:])
        remark = heading
        out.append(f"{number} {text.strip()}")
    return out


def listing(lines: List[str]) -> str:
    """The numbered lines renumbered, as RENUMBER does, and as LIST shows
    them with LISTO 7."""
    numbers: Dict[str, int] = {}
    now = 0
    for line in lines:
        old, text = line.split(None, 1)
        now += 10
        if text.startswith("REM ## ") and now > 10:
            now = (now + 99) // 100 * 100
        numbers[old] = now
    width = len(str(now))
    out: List[str] = []
    level = last = 0
    for line in lines:
        old, text = line.split(None, 1)
        for m in reversed(list(re.finditer(r"\b(?:RESTORE|TRAP|RESUME|GOTO|GOSUB|THEN|ELSE) (\d+)", outside(text)))):
            if m[1] not in numbers:
                sys.exit(f"mkbasic.py: no line {m[1]}: {text}")
            text = text[:m.start(1)] + str(numbers[m[1]]) + text[m.end(1):]
        closed, change = levels(text)
        if last and (numbers[old] > last + 10 or text.startswith("REM ## ")):
            out.append("")
        last = numbers[old]
        if text.startswith("DEF ") and level:
            sys.exit(f"mkbasic.py: LIST indents {text}: an ENDPROC before it is alone in an IF, or after one")
        out.append(f"{last:{width}} " + " " * min(16, max(0, level - closed)) + text)
        level = max(0, level + change)
    return "\n".join(out) + "\n"


def main() -> int:
    decoder, player = read("basic/mp3dec.bas"), read("basic/player.bas")
    compiled = [line.split()[1] for line in decoder if line.startswith("DEF ")] + ["PROCYWOUT"]
    code = "\n".join(line for line in decoder + player[player.index("DEF PROCYWOUT"):]
                     if not line.lstrip().startswith("REM"))
    names = sorted(set(re.findall(r"\b[A-Z][A-Z0-9]*%(?!\()", code)))
    body: List[str] = []
    for line in player + decoder:
        if line.strip() == "@TABLES":
            body += [" " + t for t in read("basic/mp3tab.bas") if t.startswith(("DIM", "FOR"))]
        elif line.strip() == "@VARIABLES":
            body += [" " + ": ".join(f"{v} = 0" for v in names[i:i + 12])
                     for i in range(0, len(names), 12)]
        else:
            body.append(line)
    # the remark of the tables' file is for that file alone
    body += [t for t in read("basic/mp3tab.bas")[1:] if t.startswith(("REM", "DATA"))]
    data = FIRST + next(i for i, line in enumerate(body) if line.startswith("DATA"))
    lines = browser(compiled)
    if len(sys.argv) > 2:
        with open(sys.argv[2], encoding="ascii") as f:
            test = f.read().splitlines()
        lines = sorted([line for line in lines if not 80 <= int(line.split()[0]) <= 180] + test,
                       key=lambda line: int(line.split()[0]))
    if int(lines[-1].split()[0]) >= FIRST:
        sys.exit("mkbasic.py: MP3.BAS reaches the numbers of src/basic")
    lines += [f"{FIRST + i} {line}".replace("RESTORE @DATA", f"RESTORE {data}")
              for i, line in enumerate(body)]
    with open(sys.argv[1], "w", encoding="ascii") as f:
        f.write(listing(sections(lines)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
