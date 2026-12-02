#!/usr/bin/env python3
"""Prints the value of the global __heap_base that a wasm module exports.

nicewasm reserves a library module's memory up to its last data segment,
but C's static data that is 0 at the start lies after it, up to
__heap_base, in no data segment. The Makefile passes this value to
nicewasm's --memory-bytes, so that the core's memory holds all of it.

Usage: heap_base.py module.wasm
"""

import sys


def leb(b: bytes, i: int, signed: bool = False) -> tuple[int, int]:
    """A LEB128 number at b[i]: its value, and the index after it."""
    result = shift = 0
    while True:
        byte = b[i]
        i += 1
        result |= (byte & 0x7F) << shift
        shift += 7
        if not byte & 0x80:
            break
    if signed and byte & 0x40:
        result -= 1 << shift
    return result, i


def main() -> int:
    b = open(sys.argv[1], "rb").read()
    if b[:4] != b"\0asm":
        sys.exit(f"{sys.argv[1]}: not a wasm module")
    i = 8
    imported_globals = 0
    globals_: list[int | None] = []
    exports: dict[str, int] = {}
    while i < len(b):
        sid = b[i]
        size, i = leb(b, i + 1)
        end = i + size
        if sid == 2:  # imports: count the globals
            n, j = leb(b, i)
            for _ in range(n):
                for _ in range(2):
                    ln, j = leb(b, j)
                    j += ln
                kind = b[j]
                j += 1
                if kind == 0:
                    _, j = leb(b, j)
                elif kind == 1:
                    j += 1
                    flags = b[j]
                    _, j = leb(b, j + 1)
                    if flags & 1:
                        _, j = leb(b, j)
                elif kind == 2:
                    flags = b[j]
                    _, j = leb(b, j + 1)
                    if flags & 1:
                        _, j = leb(b, j)
                elif kind == 3:
                    j += 2
                    imported_globals += 1
        elif sid == 6:  # globals: an i32.const init each
            n, j = leb(b, i)
            for _ in range(n):
                j += 2  # type, mutability
                if b[j] == 0x41:
                    v, j = leb(b, j + 1, signed=True)
                    globals_.append(v)
                else:
                    globals_.append(None)
                    while b[j] != 0x0B:
                        j += 1
                j += 1  # end
        elif sid == 7:  # exports
            n, j = leb(b, i)
            for _ in range(n):
                ln, j = leb(b, j)
                name = b[j:j + ln].decode()
                j += ln
                kind = b[j]
                idx, j = leb(b, j + 1)
                if kind == 3:
                    exports[name] = idx
        i = end
    if "__heap_base" not in exports:
        sys.exit(f"{sys.argv[1]}: exports no __heap_base")
    value = globals_[exports["__heap_base"] - imported_globals]
    if value is None:
        sys.exit(f"{sys.argv[1]}: __heap_base is no constant")
    print(value)
    return 0


if __name__ == "__main__":
    sys.exit(main())
