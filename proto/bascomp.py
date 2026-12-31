#!/usr/bin/env python3
"""bascomp.py: a prototype of a faster COMPILE for NiceMonMEGA65's BASIC.

It translates a whole BASIC program of words, variables and arrays with %,
to NICE assembly that runs on niceemu with no ROM, to measure what a
better compiler in the ROM would give. README.md has the dialect.

    ./bascomp.py [options] FILE.bas... -o OUT.nasm

What makes the code fast, each with a switch that turns it off:
- An array has a fixed place and size, so an element is an address with an
  index, and a check of one unsigned comparison (--call-arrays: a call of
  a routine as long as BASIC's as_one instead).
- The most used variables of a procedure are in R6-R12 while it runs
  (--no-regs: in memory). A subscript is checked once while it holds.
- An operand that the math unit still has is not written again
  (--no-mpu-reuse).

What it keeps, as COMPILE does: each subscript is checked, + and - are
checked for an overflow (--wrap: not), and each round of a loop counts
down to a poll of the break key.
"""

import argparse
import re
import sys
from typing import Any, Dict, List, Optional, Set, Tuple

DATA_BASE = 0x50000             # the variables, then the arrays
V_POLL = 0xFFFFE800
MA, MB = "@0xFFFFFF20", "@0xFFFFFF21"
LO, HI, QUOT = "@0xFFFFFF22", "@0xFFFFFF23", "@0xFFFFFF26"
TEMPS = ["R5", "R4", "R3", "R2", "R1"]
REGS = ["R6", "R7", "R8", "R9", "R10", "R11", "R12"]
TOK = re.compile(r"\s*(0x[0-9A-Fa-f]+|\d+|[A-Z][A-Z0-9]*%|[A-Z]+|<<|>>|<>|<=|>=|[-+*(),<>=])")
PREC = {"OR": 1, "XOR": 1, "AND": 2, "+": 4, "-": 4, "*": 5, "DIV": 5, "<<": 6, ">>": 6}
OPS = {"+": "ADD", "-": "SUB", "AND": "AND", "OR": "OR", "XOR": "XOR", "<<": "SHL", ">>": "SHR"}
INVERSE = {"<": ">=", ">=": "<", ">": "<=", "<=": ">", "=": "<>", "<>": "="}
Node = Tuple[Any, ...]


def word(x: int) -> int:
    x &= 0xFFFFFFFF
    return x - (x >> 31 << 32)


def fold(o: str, a: int, b: int) -> int:
    u = a & 0xFFFFFFFF
    if o in ("<<", ">>") and b > 31:
        return 0
    return word({"+": a + b, "-": a - b, "*": a * b, "AND": a & b, "OR": a | b, "XOR": a ^ b,
                 "<<": u << (b & 31), ">>": u >> (b & 31), "DIV": int(a / b) if b else 0}[o])


class Parser:
    """An expression of words: numbers, variables, elements, operators, and
    the functions MULH, SAR, and PEEK of a
    constant."""

    def __init__(self, text: str) -> None:
        self.toks: List[str] = []
        at = 0
        text = text.strip()
        while at < len(text):
            m = TOK.match(text, at)
            if not m:
                raise SyntaxError(f"{text[at:]!r} in {text!r}")
            self.toks.append(m[1])
            at = m.end()
        self.p = 0

    def take(self, want: str = "") -> str:
        t = self.toks[self.p]
        if want and t != want:
            raise SyntaxError(f"{want} expected in {' '.join(self.toks)}")
        self.p += 1
        return t

    def next(self) -> str:
        return self.toks[self.p] if self.p < len(self.toks) else ""

    def prim(self) -> Node:
        t = self.take()
        if t == "(":
            n = self.expr(1)
            self.take(")")
            return n
        if t == "-":
            n = self.prim()
            return ("c", word(-n[1])) if n[0] == "c" else ("b", "-", ("c", 0), n)
        if t[0].isdigit():
            return ("c", word(int(t, 0)))
        if self.next() == "(":
            self.take()
            args = [self.expr(1)]
            while self.next() == ",":
                self.take()
                args.append(self.expr(1))
            self.take(")")
            if t.endswith("%"):
                return ("e", t, args[0])
            if t == "PEEK" and args[0][0] == "c":
                return ("p", args[0][1])
            if t not in ("MULH", "SAR") or len(args) != 2:
                raise SyntaxError(t)
            return ("f", t, args[0], args[1])
        if not t.endswith("%"):
            raise SyntaxError(t)
        return ("v", t)

    def expr(self, least: int) -> Node:
        n = self.prim()
        while PREC.get(self.next(), 0) >= least:
            o = self.take()
            r = self.expr(PREC[o] + 1)
            n = ("c", fold(o, n[1], r[1])) if n[0] == r[0] == "c" else ("b", o, n, r)
        return n


def parse(text: str) -> Node:
    p = Parser(text)
    n = p.expr(1)
    if p.next():
        raise SyntaxError(text)
    return n


def comparison(text: str) -> Tuple[Node, str, Node]:
    p = Parser(text)
    l = p.expr(1)
    o = p.take()
    r = p.expr(1)
    if o not in INVERSE or p.next():
        raise SyntaxError(text)
    return l, o, r


def uses_mpu(n: Node) -> bool:
    if n[0] == "f":
        return n[1] == "MULH" or uses_mpu(n[2]) or uses_mpu(n[3])
    if n[0] == "b":
        return n[1] in ("*", "DIV") or uses_mpu(n[2]) or uses_mpu(n[3])
    return n[0] == "e" and uses_mpu(n[2])


def split(line: str) -> List[str]:
    return [s.strip() for s in line.split(":") if s.strip()]


class Compiler:
    def __init__(self, args: argparse.Namespace) -> None:
        self.a = args
        self.out: List[str] = []
        self.vars: Dict[str, int] = {}
        self.arrays: Dict[str, Tuple[int, int]] = {}
        self.data: List[int] = []
        self.labels = 0
        self.procs: Dict[str, List[str]] = {}
        self.main: List[str] = []
        self.sizes: Dict[str, int] = {}
        self.top = DATA_BASE + 512
        self.reg: Dict[str, str] = {}
        self.checked: Dict[str, Tuple[int, int]] = {}
        self.ma: Optional[str] = None
        self.mb: Optional[str] = None
        self.blocks: List[Any] = []
        self.written: Set[str] = set()
        self.start([], False)

    # ---- The output ----

    def e(self, text: str) -> None:
        self.out.append("                " + text)

    def label(self) -> str:
        self.labels += 1
        return f"K{self.labels}"

    def place(self, name: str, loop: bool = False) -> None:
        """A label. What the code knew of the registers no longer holds."""
        if loop:
            self.out.append(".ALIGN 2")
        self.out.append(name)
        self.checked = {}
        self.ma = self.mb = None

    # ---- Variables and registers ----

    def start(self, lines: List[str], regs: bool) -> None:
        """A new procedure: its registers, by the uses, 8 times as many in
        each loop."""
        self.free = list(TEMPS)
        self.reg = {}
        self.checked = {}
        self.ma = self.mb = None
        self.blocks = []
        self.written = set()
        use: Dict[str, int] = {}
        depth = 0
        for line in lines:
            for s in split(line):
                if s.startswith(("NEXT", "LOOP")):
                    depth -= 1
                for v in re.findall(r"\b[A-Z][A-Z0-9]*%(?!\()", s):
                    use[v] = use.get(v, 0) + 8 ** depth
                for v in re.findall(r"(?:^|THEN |ELSE |FOR )([A-Z][A-Z0-9]*%) *[-+]?=", s):
                    self.written.add(v)
                if s.startswith(("FOR ", "DO")):
                    depth += 1
        if regs:
            best = sorted(use, key=lambda v: -use[v])[:len(REGS)]
            self.reg = dict(zip(best, REGS))

    def cell(self, name: str) -> str:
        if name not in self.vars:
            self.vars[name] = DATA_BASE + len(self.vars)
        return f"@{self.vars[name]:#x}"

    def var(self, name: str) -> str:
        return self.reg.get(name) or self.cell(name)

    def temp(self) -> str:
        return self.free.pop()

    def give(self, operand: str) -> None:
        for r in re.findall(r"R\d+", operand):
            if r in TEMPS and r not in self.free:
                self.free.append(r)

    def changed(self, operand: str) -> None:
        """operand has a new value, so the math unit's copy is an old one."""
        for unit in ("ma", "mb"):
            old = getattr(self, unit)
            if old and (old == operand or (operand[0] == "R" and re.search(operand + r"\b", old))
                        or (operand[0] == "@" and "[" in operand and old[0] == "@")
                        or (operand[0] == "@" and "[" in old)):
                setattr(self, unit, None)

    # ---- Expressions ----

    def load(self, unit: str, operand: str) -> None:
        """An operand of the math unit, unless it is there."""
        if getattr(self, unit) != operand or self.a.no_mpu_reuse:
            self.e(f"MOVE {MA if unit == 'ma' else MB}, {operand}")
        keep = operand not in (HI, LO, QUOT) and not any(re.search(t + r"\b", operand) for t in TEMPS)
        setattr(self, unit, operand if keep else None)

    def both(self, l: Node, r: Node) -> Tuple[str, str]:
        """The operands of l and r; a product not read yet goes to a
        register before r needs the math unit."""
        a = self.value(l)
        if a in (HI, LO, QUOT) and uses_mpu(r):
            t = self.temp()
            self.e(f"MOVE {t}, {a}")
            a = t
        return a, self.value(r)

    def value(self, n: Node, dst: str = "") -> str:
        """The operand that has n's value, dst if it needs a register."""
        kind = n[0]
        if kind == "c":
            return str(n[1])
        if kind == "v":
            return self.var(n[1])
        if kind == "p":
            return f"@{n[1] & 0xFFFFFFFF:#x}"
        if kind == "e":
            return self.element(n[1], n[2])
        o = n[1]
        if o in ("MULH", "*", "DIV"):
            l, r = (n[2], n[3])
            a, b = self.both(l, r)
            if o != "DIV" and (a == self.mb or b == self.ma) and a != self.ma:
                a, b = b, a     # the unit has one of them on the other side
            self.load("ma", a)
            self.load("mb", b)
            self.give(a)
            self.give(b)
            return {"MULH": HI, "*": LO, "DIV": QUOT}[o]
        a, b = self.both(n[2], n[3])
        self.give(a)
        self.give(b)
        d = dst or self.temp()
        if o == "SAR":
            self.e(f"C<0[M] R0, {a}, 1")
            self.e(f"C>0 {d}, {a}, {b}")
        elif o in "+-" and not self.a.wrap:
            self.e(f"{OPS[o]}[M] {d}, {a}, {b}")
            self.e("?V JMP err_quant")
        else:
            self.e(f"{OPS[o]} {d}, {a}, {b}")
        return d

    def element(self, name: str, sub: Node) -> str:
        if name not in self.arrays:
            raise SyntaxError(f"no DIM of {name}")
        base, size = self.arrays[name]
        c = 0
        if self.a.call_arrays:
            r = self.value(sub)
            self.e(f"MOVE R10, {r}")
            self.give(r)
            self.e(f"MOVE R11, d_{name[:-1]}")
            self.e("CALL as_one")
            t = self.temp()
            self.e(f"MOVE {t}, R10")
            return "@" + t
        while sub[0] == "b" and sub[1] in "+-":
            if sub[3][0] == "c":
                c += sub[3][1] if sub[1] == "+" else -sub[3][1]
                sub = sub[2]
            elif sub[2][0] == "c" and sub[1] == "+":
                c += sub[2][1]
                sub = sub[3]
            else:
                break
        if sub[0] == "c":
            if not 0 <= sub[1] + c < size:
                raise SyntaxError(f"{name}({sub[1] + c})")
            return f"@{base + sub[1] + c:#x}"
        key = sub[1] if sub[0] == "v" and sub[1] in self.reg else ""
        r = self.value(sub)
        if not re.fullmatch(r"R\d+", r):
            t = self.temp()
            self.e(f"MOVE {t}, {r}")
            r = t
        # One unsigned comparison is 0 <= i and i + c < size, but for a c
        # below 0, where i - |c| >= 0 takes one more.
        lo, hi = max(0, -c), size - c
        known = self.checked.get(key, (0, 1 << 32)) if key else (0, 1 << 32)
        if hi < known[1]:
            self.e(f"CMP {r}, {hi}")
            self.e("?!C JMP err_subscript")
        if lo > known[0]:
            self.e(f"CMP {r}, {lo}")
            self.e("?C JMP err_subscript")
        if key:
            self.checked[key] = (max(lo, known[0]), min(hi, known[1]))
        return f"@{base + c:#x}[{r}]"

    # ---- Statements ----

    def assign(self, text: str) -> None:
        m = re.match(r"([A-Z][A-Z0-9]*%)( *\(.*?)? *([-+]?)= *(.*)$", text)
        if not m:
            raise SyntaxError(text)
        if m[2]:                # an element: its ) may be a later one
            at = text.index("= ")
            left, right, op = text[:at].rstrip(), text[at + 2:], ""
            if left[-1] in "+-":
                left, op = left[:-1].rstrip(), left[-1]
        else:
            left, op, right = m[1], m[3], m[4]
        target, value = parse(left), parse(right)
        if op:
            value = ("b", op, target, value)
        if target[0] == "v":
            d = self.var(target[1])
            o = self.value(value, d)
            if o != d:
                self.e(f"MOVE {d}, {o}")
            self.give(o)
            self.checked.pop(target[1], None)
        else:
            o = self.value(value)
            if o in (HI, LO, QUOT) and uses_mpu(target[2]):
                t = self.temp()
                self.e(f"MOVE {t}, {o}")
                o = t
            d = self.element(target[1], target[2])
            self.e(f"MOVE {d}, {o}")
            self.give(d)
            self.give(o)
        self.changed(d)
        if len(self.free) != len(TEMPS):
            raise AssertionError(f"registers lost in {text}")

    def branch(self, text: str, target: str, when: bool, back: bool = False) -> None:
        """A jump to target when the comparison text is when."""
        l, o, r = comparison(text)
        if not when:
            o = INVERSE[o]
        jump = "JMPR" if back else "JMP"
        if o in ("=", "<>") and r == ("c", 0) and l[0] == "b" and l[1] == "AND":
            a, b = self.both(l[2], l[3])
            self.e(f"AND[M] R0, {a}, {b}")
        else:
            if o in (">", "<=") and r[0] == "c" and r[1] < 0x7FFFFFFF:
                o, r = {">": ">=", "<=": "<"}[o], ("c", r[1] + 1)
            a, b = self.both(l, r)
            if o in (">", "<="):
                a, b, o = b, a, {">": "<", "<=": ">="}[o]
            self.e(f"CMP {a}, {b}")
            if o in ("<", ">=") and b != "0":
                self.e("?V XOR R14, R14, 0x10000000")
        self.give(a)
        self.give(b)
        self.e({"=": "?Z", "<>": "?!Z", "<": "?N", ">=": "?!N"}[o] + f" {jump} {target}")

    def poll(self) -> None:
        self.e(f"DEC[M] @{V_POLL:#x}, @{V_POLL:#x}")
        self.e("?Z CALL poll_tick")

    def loop_of(self, kind: str) -> Any:
        for b in reversed(self.blocks):
            if b[0] == kind:
                return b
        raise SyntaxError(f"no {kind}")

    def one_line_if(self, cond: str, then: str, other: str) -> None:
        if then == "EXIT" and not other:
            self.branch(cond, self.loop_of("DO")[2], True)
            return
        no = self.label()
        self.branch(cond, no, False)
        known, ma, mb = dict(self.checked), self.ma, self.mb
        for s in split(then):
            self.statement(s)
        if other:
            end = self.label()
            self.e(f"JMP {end}")
            self.place(no)
            self.checked, self.ma, self.mb = dict(known), ma, mb
            for s in split(other):
                self.statement(s)
            no = end
        after = self.checked
        self.place(no)
        self.checked = {v: b for v, b in known.items() if after.get(v) == b}

    def line(self, line: str) -> None:
        line = line.strip()
        if m := re.match(r"IF (.+?) THEN (.+?)(?: ELSE (.+))?$", line):
            self.one_line_if(m[1], m[2], m[3] or "")
            return
        if m := re.match(r"IF (.+?) THEN$", line):
            no = self.label()
            self.branch(m[1], no, False)
            self.blocks.append(["IF", no, dict(self.checked)])
            return
        for s in split(line):
            self.statement(s)

    def statement(self, s: str) -> None:
        word0 = s.split()[0]
        if word0 == "REM":
            return
        if word0 == "ELSE":
            b = self.blocks[-1]
            end = self.label()
            self.e(f"JMP {end}")
            self.place(b[1])
            self.checked = dict(b[2])
            b[1], b[2] = end, {}
        elif word0 == "ENDIF":
            b = self.blocks.pop()
            self.place(b[1])
        elif word0 == "DO":
            top, end = self.label(), self.label()
            self.blocks.append(["DO", top, end])
            self.place(top, True)
            if m := re.match(r"DO (WHILE|UNTIL) (.+)", s):
                self.branch(m[2], end, m[1] == "UNTIL")
        elif word0 == "LOOP":
            b = self.blocks.pop()
            self.poll()
            if m := re.match(r"LOOP (WHILE|UNTIL) (.+)", s):
                self.branch(m[2], b[1], m[1] == "WHILE", True)
            else:
                self.e(f"JMP {b[1]}")
            self.place(b[2])
        elif word0 == "EXIT":
            self.e(f"JMP {self.loop_of('DO')[2]}")
        elif word0 == "FOR":
            self.for_loop(s)
        elif word0 == "NEXT":
            self.next_loop()
        elif word0 == "POKE":
            m = re.match(r"POKE (0x\w+), (.+)", s)
            if not m:
                raise SyntaxError(s)
            o = self.value(parse(m[2]))
            self.e(f"MOVE @{m[1]}, {o}")
            self.give(o)
        elif word0 == "READ":
            d = self.element_or_var(s[5:])
            self.e(f"MOVE R5, {self.cell('READ%')}")
            self.e(f"MOVE {d}, @data[R5]")
            self.e(f"ADD {self.cell('READ%')}, R5, 1")
            self.give(d)
        elif m := re.match(r"GET#1, ([A-Z0-9]+%)\((.+)\), ([A-Z0-9]+%)$", s):
            # Reads up to N% bytes, one in each element from A%(I%) on, and
            # sets N% to those read.
            base, size = self.arrays[m[1]]
            self.e(f"MOVE R1, {self.value(parse(m[2]))}")
            self.free = list(TEMPS)
            self.e(f"MOVE R2, {self.var(m[3])}")
            self.e("ADD R3, R1, R2")
            self.e(f"CMP R3, {size + 1}")
            self.e("?!C JMP err_subscript")
            self.e(f"ADD R1, R1, {base:#x}")
            self.e("CALL get_block")
            self.e(f"MOVE {self.var(m[3])}, R1")
        elif s.startswith("PROC"):
            self.e(f"CALL p_{s[4:]}")
            self.ma = self.mb = None
            if self.a.stop and s[4:] == self.a.stop[0]:
                self.e(f"ADD {self.cell('STOP%')}, {self.cell('STOP%')}, 1")
                self.e(f"CMP {self.cell('STOP%')}, {self.a.stop[1]}")
                self.e("?Z HALT")
        elif word0 == "END":
            self.e("HALT")
        elif word0 == "DIM":
            pass
        else:
            self.assign(s)

    def element_or_var(self, text: str) -> str:
        n = parse(text)
        return self.var(n[1]) if n[0] == "v" else self.element(n[1], n[2])

    def for_loop(self, s: str) -> None:
        m = re.match(r"FOR (\S+) = (.+?) TO (.+?)(?: STEP (\S+))?$", s)
        if not m:
            raise SyntaxError(s)
        first, limit, step = parse(m[2]), parse(m[3]), int(m[4] or 1)
        self.assign(f"{m[1]} = {m[2]}")
        top, end = self.label(), self.label()
        if limit[0] != "c":
            cell = f"FOR{len(self.blocks)}{len(self.vars)}%"
            self.assign(f"{cell} = {m[3]}")
            limit = ("v", cell)
        d = self.var(m[1])
        if first[0] != "c" or limit[0] != "c":
            self.compare_limit(d, limit, step)
            self.e(f"{'?N' if limit[0] != 'c' else '?!N'} JMP {end}")
        elif (limit[1] - first[1]) * step < 0:
            raise SyntaxError("a loop of no round")
        self.blocks.append(["FOR", top, end, m[1], limit, step])
        self.place(top, True)

    def compare_limit(self, d: str, limit: Node, step: int) -> None:
        """With a constant limit: N while the loop goes on. With a variable
        one: not N."""
        if limit[0] == "c":
            if step > 0:
                self.e(f"CMP {d}, {limit[1] + 1}")
            else:
                self.e(f"CMP {limit[1] - 1}, {d}")
        else:
            v = self.var(limit[1])
            self.e(f"CMP {v}, {d}" if step > 0 else f"CMP {d}, {v}")
            self.e("?V XOR R14, R14, 0x10000000")

    def next_loop(self) -> None:
        _, top, end, name, limit, step = self.blocks.pop()
        d = self.var(name)
        self.poll()
        self.e(f"ADD[M] {d}, {d}, {step}")
        self.e("?V JMP err_quant")
        self.compare_limit(d, limit, step)
        self.e(f"{'?N' if limit[0] == 'c' else '?!N'} JMPR {top}")
        self.place(end)

    # ---- The program ----

    def program(self, text: str) -> None:
        now = self.main
        for raw in text.splitlines():
            line = re.sub(r"^\s*\d+ ", "", raw).strip()
            if not line or line.startswith("REM"):
                continue
            if line.startswith("DATA "):
                self.data += [word(int(x, 0)) for x in line[5:].split(",")]
            elif m := re.match(r"DEF PROC(\w+)$", line):
                now = self.procs.setdefault(m[1], [])
            elif line == "ENDPROC":
                now = self.main
            else:
                now.append(line)
                for s in split(line):
                    if s.startswith("DIM "):
                        for name, n in re.findall(r"([A-Z0-9]+%)\((\d+)\)", s):
                            self.arrays[name] = (self.top + 2, int(n) + 1)
                            self.top += int(n) + 3

    def body(self, name: str, lines: List[str], regs: bool) -> None:
        self.start(lines, regs)
        for v, r in self.reg.items():
            self.e(f"MOVE {r}, {self.cell(v)}")
        for line in lines:
            try:
                self.line(line)
            except (SyntaxError, IndexError) as x:
                sys.exit(f"{name}: {line}: {x}")
        if self.blocks:
            sys.exit(f"{name}: a block is open: {self.blocks}")
        for v, r in self.reg.items():
            if v in self.written:
                self.e(f"MOVE {self.cell(v)}, {r}")

    def compile(self) -> str:
        for t in ("MOVE R13, 0xFFFFD000", f"MOVE @{V_POLL:#x}, 64"):
            self.e(t)
        self.body("the program", self.main, False)
        self.e("HALT")
        for name, lines in self.procs.items():
            self.out += [".ALIGN 2", f"p_{name}"]
            self.body(name, lines, not self.a.no_regs and not self.a.call_arrays)
            self.e("RET")
        self.out += ["p_end"] + RUNTIME.splitlines()
        for name, (base, size) in self.arrays.items():
            self.out += [f"d_{name[:-1]}", f"                .DAT {base - 2:#x}, 0, 1"]
        self.out.append("data")
        for i in range(0, len(self.data), 8):
            self.e(".DAT " + ", ".join(map(str, self.data[i:i + 8])))
        self.out.append(f"                .ORG {DATA_BASE:#x}")
        self.e(".RES 512")
        if len(self.vars) > 512:
            sys.exit("too many variables")
        for name, (base, size) in self.arrays.items():
            self.e(f".DAT {size}, 0")
            self.e(f".RES {size}")
        return "\n".join(self.out) + "\n"


# The errors halt with R1 the kind, and R2 where. as_one is as long as
# BASIC's; poll_tick stands for BASIC's, which reads the keyboard.
RUNTIME = """
err_quant
                MOVE    R1, 14
                HALT
err_subscript
                MOVE    R1, 9
                HALT
poll_tick
                MOVE    @0xFFFFE800, 64
                RET
get_block
                CLR     R3
gb_next
                CMP     R3, R2
        ?Z      JMP     gb_done
                MOVE    R4, @0xFFFFFF00
                AND[M]  R0, R4, 0x200
        ?!Z     JMP     gb_done
                AND     @R1++, R4, 0xFF
                ADD     R3, R3, 1
                JMP     gb_next
gb_done
                MOVE    R1, R3
                RET
as_one
                ADD     R12, @R11, @as_vend
                CMP     R10, @R12
        ?!C     JMP     err_subscript
                TST     @1[R12]
        ?!Z     JMP     err_subscript
                AND[M]  R0, @2[R11], 1
        ?Z      DBL     R10, R10
                ADD     R10, R10, R12
                ADD     R10, R10, 2
        ?!Z     OR      R10, R10, 0
                RET
as_vend
                .DAT    0
"""


def main() -> None:
    p = argparse.ArgumentParser(description="A prototype of a faster COMPILE.")
    p.add_argument("files", nargs="+")
    p.add_argument("-o", "--output", required=True)
    p.add_argument("--no-regs", action="store_true")
    p.add_argument("--call-arrays", action="store_true")
    p.add_argument("--no-mpu-reuse", action="store_true")
    p.add_argument("--wrap", action="store_true")
    p.add_argument("--stop", nargs=2, metavar=("PROC", "N"),
                   help="halt after call N of the procedure, to compare its arrays with the C's")
    p.add_argument("--map", help="write the address of each variable and array to this file")
    a = p.parse_args()
    c = Compiler(a)
    for f in a.files:
        with open(f, encoding="ascii") as h:
            c.program(h.read())
    with open(a.output, "w", encoding="ascii") as h:
        h.write(c.compile())
    if a.map:
        with open(a.map, "w", encoding="ascii") as h:
            for name, at in list(c.vars.items()) + [(n + "()", b) for n, (b, _) in c.arrays.items()]:
                h.write(f"{at:#x} {name}\n")


if __name__ == "__main__":
    main()
