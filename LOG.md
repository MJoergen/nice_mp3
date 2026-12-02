# Log

Investigations: measurements, and the options weighed. Newest first.

## 2026-12-02: the decoder in C, measured (step 1)

The question of step 1: does an MP3 decoder in C, translated by
nicebuild, keep up with 44.1 kHz stereo on the board?

**The decoder.** `src/decoder/mp3dec.c` is minimp3 (CC0, commit
48e3a085) with its Layer III path in fixed point, function by function,
so that each can be held against its original. The samples are int32
with 26 fraction bits (FRAC). A product with a constant is the high word
of a 32 by 32 bit product, which nicewasm turns into the math unit's
`SMUL_HI`: two loads, three moves to and from the unit, and an add, for a
step of the synthesis window. The tables that need x^(4/3) or 2^(k/4) are
made by `tools/mktables.py`; the constants of the transforms are `Q31(c)`,
folded by the compiler. The NICE build has no floating point: the only
float code in it is the C library's `printf`, in the bench.

**The fraction bits.** Measured, with minimp3's float values at each
stage on the conformance streams and five songs:

| Stage | Songs, largest | `l3-si_huff`, largest |
|---|---|---|
| After the Huffman decoding | 0.48 | 2.44 |
| After the IMDCT | 0.51 | 3.89 |
| After the DCT of the synthesis | 0.53 | 3.89 |
| A sum of the window, in 16-bit steps | 39516 | 272776 |

Full scale is about 0.5. `l3-si_huff` is driven eight times over full
scale. With 23 fraction bits the output was 1 step off in about 14% of
the samples (RMS 0.37 steps against the ISO reference), mostly from the
truncation of the products in the window's sums, which come out with
only 5 fraction bits there. Each fraction bit of the samples is one more
in those sums. With UBSan's overflow checks on every stream, 26, 27, and
28 bits run without an overflow, and 29 overflows in `l3-si_huff`. 26
leaves that stream a factor 8, and music a factor of about 64.

With 26 bits, against the ISO reference output of all 15 streams:

| | Largest difference | RMS, in 16-bit steps |
|---|---|---|
| nice_mp3 | 1 | 0.118 to 0.185 |
| minimp3, float | 1 | 0.008 to 0.327 |
| ISO 11172-4, full accuracy | 2 | 0.289 |

The NICE build gives the host build's samples to the bit, by the hash
of `src/bench/decbench.c`.

**The speed.** niceemu's instruction counts, read around each frame:

| Stream | Instructions a second of sound | The most in a frame |
|---|---|---|
| `l3-compl`, 48 kHz mono | 20.4 M | 509 K |
| `l3-sin1k0db`, 44.1 kHz stereo, 128 kbit/s | 25.4 M | 680 K |
| A song, 44.1 kHz stereo, 111 kbit/s, 30 s | 26.2 M | 731 K |
| A song, 128 kbit/s, 30 s | 26.1 M | 694 K |
| A song, 128 kbit/s, 30 s | 26.4 M | 747 K |
| A song at 320 kbit/s (re-encoded by LAME), 30 s | 27.7 M | 785 K |

nice_cpu's `bench/pipecycles.py`, on the trace of four frames of
`l3-sin1k0db`, estimates 1.96 cycles an instruction on the pipelined
core. Of the cycles above one an instruction, a quarter are waits for
the math unit's product, and about half are the reads of data: the bus,
and the cycle that a read takes to arrive.

So on the board, at 100 MHz, the decoder takes about 51% of the
processor for 128 kbit/s, 54% at 320 kbit/s, and 59% for the slowest
frame at 320 kbit/s (785 K · 1.96 = 1.54 M cycles in 26.1 ms). It keeps
up, in C, with no assembly yet. A mono stream costs 80% of a stereo
one: the synthesis runs for both channels, as minimp3's does.

**Where the time goes**, per function, built without inlining, on
`l3-sin1k0db`, each product counted to its caller:

| Part | Share |
|---|---|
| The synthesis window (`mp3d_synth`, `mp3d_synth_pair`) | 54% |
| The IMDCT (`L3_imdct36`, `L3_dct3_9`) | 21% |
| The DCT-II of the synthesis | 14% |
| The antialias butterflies | 7% |
| The Huffman decoding, the scale factors, and the stereo | 3% |

A sine has few Huffman codes; a song has more, but the rest of the work
is the same in every frame, so the counts above vary by 10% at most.

**The size.** The bench is 29,925 words: 14,195 of code (the C
library's `printf` among them), and 15,730 of memory, of which the
input buffer is 4,096 and the wasm stack 2,048.

**What it means for the plan.** 44.1 kHz stereo is in reach without the
fallbacks of step 1 (22.05 kHz, or mono). The C decoder leaves BASIC
about 40% of the time between two calls of Play. Writing the synthesis
window in assembly is the first thing to try if that is too little: it
is half of the time, in 8 instructions a step of the window, of which
the translation's loads and moves are most.
