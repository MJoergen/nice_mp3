# A decoder in BASIC

`mp3dec.bas` decodes and plays an MP3 file in BASIC alone. It needs a
faster `COMPILE` than NiceMonMEGA65 has, so it does not run there.
`bascomp.py` is a prototype of that compiler: it makes a program for
niceemu, with no ROM, to measure what the compiler would give. LOG.md,
2026-12-31, has the measurements.

    make -j proto-test                    # the samples against the C decoder's
    make proto-bench PROTO_FILE=x.mp3     # the cycles, by procedure

| File | What it is |
|---|---|
| `mp3dec.bas` | The decoder, `src/decoder/mp3dec.c` stage by stage, with the same arithmetic |
| `mp3tab.bas` | Its tables as `DATA`, written by `mktab.py` from the C's headers |
| `bascomp.py` | The compiler |
| `check.py`, `frames.c` | The test of a stream: the samples played are the C decoder's, with no underrun |
| `profile.py` | The cycles of two frames, by nice_cpu's `pipecycles.py` |

## What the compiler would have to add

- **`MULH(A%, B%)`**, the high word of the product, from the math unit's
  `SMUL_HI`. The decoder's samples are fixed point, as doubles are too
  slow. `*` and `DIV` of words use the math unit too.
- **`SAR(A%, N%)`**, a shift right that keeps the sign.
- **Shifts by a variable** as words. Today only a constant count is.
- **Arrays at fixed places.** The code has the address and the size of an
  array, so a `DIM` comes before the `COMPILE`, with constant sizes, and
  the array does not move while the code is there.
- **Variables in registers.** The seven most used of a procedure are in
  R6 to R12 while it runs, a use in a loop counting 8 times one outside.
- **A subscript checked once**, by one unsigned comparison, until its
  variable changes or a loop starts.
- **The math unit's operands** not written again when they are there.
- **`GET#1, A%(I%), N%`**, which reads up to `N%` bytes, one in each
  element, and sets `N%` to those read. The monitor's `mon_fs_read`
  writes a byte a word already.
- **`POKE` and `PEEK` of a constant address** in a procedure of words.

The errors stay: a subscript out of range, and a sum that does not fit a
word. So does the count to a poll of the break key in each loop.

## What differs from BASIC

- The lines have no numbers.
- Only variables and arrays with `%` exist, and only what the decoder
  uses of the statements.
- The lines outside the procedures are compiled too. BASIC would
  interpret them.
- The code does not write `V_CUR`, the line for an error's message. A
  table of the lines' addresses would replace it.
- An error halts, with 9 in R1 for a subscript and 14 for a quantity.
