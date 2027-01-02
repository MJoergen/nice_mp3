# Log

Investigations: measurements, and the options weighed. Newest first.

## 2027-01-02: the player in BASIC alone, on the board

NiceMonMEGA65 V4.2 has the `COMPILE` that the next entry proposed
(NiceMonMEGA65#279). `MP3PURE.BAS` is the browser of `MP3.BAS` with the
core and the decoder in BASIC. It plays in real time on a MEGA65 R6, with
a build before the release, `V4.1-24-g218965b-dirty`.

**The speed.** `tests/pure/board.bas`, the first 10 s of each file,
44.1 kHz stereo, no underrun. The share is the time in the calls that put
samples into the FIFO, the card's reads in it, and the screen not:

| File | Of the R6 |
|---|---:|
| Pink noise, 128 kbit/s and up, variable | 78.6 % |
| Pink noise, 320 kbit/s | 86.8 % |
| A song, 128 kbit/s | 73.5 % |
| A song, 320 kbit/s | 85.1 % |
| Five songs of the card | 71.6 to 74.2 % |
| WAV, 16 bits | 49.6 % |

The next entry expected 70 to 75 % at 320 kbit/s, 10 points too few.

**The screen and the keys** have the rest. `tests/pure/keys.bas` gives
the browser its keys from the program while the song at 320 kbit/s plays:
the cursor, the folder above and back, the volume and the modes, a pause,
and seeks. None had an underrun. The FIFO, looked at once a round, never
had fewer than 2,873 of its 4,096 samples. `PROCROWS` calls Play between
its rows for this, which `MP3.BAS` does now too.

**The samples** are the C decoder's to the bit for the 15 conformance
streams, on the ROM in niceemu at 50 MIPS. The core's test of seeks,
volume, and errors gives the same screen and passes the same check.

**The memory.** 20,000 words are free once all is compiled. BASIC keeps
a character a word, and the play order had a copy of each name, so a
folder of 250 songs ended the program with `Out of memory`. The order has
their places now (`PL%`), a name of another folder is found with `DIR$`
again, and the list stops with a message when 5,000 words are left: 366
names of 40 characters, or 500 of 20. `LOAD` from the card takes 4.8 s,
and the start under a second.

**`PEEK` and `POKE`.** `MP3PURE.BAS` had 5 and 8 of them, and has 5
`POKE`s now: three for the samples, and two for the rate, at the start and
for a pause. `SAMPLE` alone resets the player, `RSAMPLE` has the samples
in the FIFO, and `SCRCOL` the user's colors. An underrun is a FIFO that
is empty when samples go in, and no longer the flag of `PCM_STATUS`. Both
find the same tracks. The flag was read once a call of Play, so a call
that ran dry twice counted once: at 12 to 16 MIPS the count is twice the
flag's, and the same where each granule runs dry. The load on the R6 is as
in the table, within 0.1 points. The five need two statements that BASIC
does not have.

**Not done:** the R3 is not tried, and no file played to its end on the
board but the WAV.

## 2026-12-31: a decoder in BASIC, and the COMPILE that it needs

Can BASIC alone decode and play, with `COMPILE` of NiceMonMEGA65? Not
with V4.0.1's. With a better compiler, and no new hardware, it can by
nice_cpu's model of the core. None of this ran on a board.

**Today's `COMPILE`.** Three inner loops, the window of the synthesis,
the DCT, and the Huffman codes, in compiled BASIC on V4.0.1's ROM in
niceemu, with the cycles of `pipecycles.py`:

| Loop | Today | Words, arrays at fixed places | And variables in registers |
|---|---:|---:|---:|
| The window, 1920 products | 231K cycles | 39K | 21K |
| The DCT, 4 slots | 99K | 12K | 7.7K |
| The Huffman codes, 128 pairs | 89K | 22K | 13K |

The rest scaled from these, 44.1 kHz stereo takes over 400 % of the
processor. The FPU, the doubles' two words, and the routine that finds
an element take the time.

**The whole decoder.** `proto/mp3dec.bas` is `mp3dec.c` in BASIC, stage
by stage, and `proto/bascomp.py` the prototype of a compiler for it
(proto/README.md). `make proto-test`: its samples are the C decoder's to
the bit for all 15 conformance streams, played in niceemu at 50 MIPS
with no underrun. For a song at 44.1 kHz stereo and 320 kbit/s, two
frames of it:

| The compiler | Instructions a second | Of 100 MHz |
|---|---:|---:|
| All of it | 25.2M | 53 % |
| No check of an overflow (`--wrap`) | 21.5M | 48 % |
| The math unit's operands always written (`--no-mpu-reuse`) | 26.3M | 56 % |
| The variables in memory (`--no-regs`) | 34.9M | 79 % |
| And a call for each element, as today (`--call-arrays`) | 99.2M | 243 % |

At 128 kbit/s it is 21.7M instructions and 46 %. The C decoder takes
27.7M, and 54 % by the same model. The window has 35 % of the
instructions, the IMDCT 19 %, the Huffman codes 14 %, and the DCT 13 %.

**What the 53 % leaves out**, by estimate: the card's reads, 13 % at
320 kbit/s from the 330 cycles a byte of 2026-12-02; the program's lines
outside the procedures, which BASIC interprets, 2 to 3 %; and BASIC's
own `poll_tick`, 4,230 times a second, about 1 %. That is about 70 %. The
model and the card gave less than the board for the C core, which takes
73 % there, so the board would show some 70 to 75 %, as the core.

**A dot product** as a routine of the ROM took 16 cycles a product, and
the loop with its variables in registers 11, as each element of the
window serves two products there.

**The size.** The code is 9.7K words, and the arrays and tables 23K. The
program's lines are some 21K words more, so it fits the 116K words below
`HIMEM`. No procedure has more than 30 variables, within the 31 of
today's `COMPILE`.

## 2026-12-20: nice_cpu V4.0 and NiceMonMEGA65 V4.0.1 (V2.0)

nice_cpu V4.0 moves a program under the monitor from `0x8000` to
`0x40000` (nice_cpu#257, NiceMonMEGA65#238). The program's RAM is
`0x40000`–`0x5DFFF` on the MEGA65, and BASIC's default `HIMEM` is
`0x5C800` from V4.0.1, below the TLS area of its client, where V4.0 had
`0x5DC00`. The core moves by the same `0x38000`, from `0x16000` to
`0x4E000`, so BASIC keeps its 57K words below it, and `CORE_TOP` is
`0x5C800`. The pins are two now: NiceMonMEGA65's third number, V4.0.1,
pins nice_cpu's V4.0.

**The checks of `MP3.BAS`.** The dispatch table is 1.11 on V3.4 to
V4.0, so its version does not tell V4.0 from V3.5. `HIMEM` does: up to
`0x1DC00` before V4.0, and above `0x40000`, where BASIC's program
starts, from V4.0 on. The Nexys4DDR's `HIMEM` is `0x4DC00`, below the
core, so `MP3.BAS` reads `PCM_STATUS`, `0xFFFFFF0C`, as the core's Init
does, before it sets `HIMEM`: 0 is no sample player. In niceemu, V3.3's
ROM gives "nice_mp3 needs NiceMonMEGA65 V4.0 or later", and on the
Nexys4DDR with V4.0.1 `MP3.BAS` gives "No sample player: nice_mp3 needs
a MEGA65". None of BASIC's keywords since V3.3, `COMPILE`, `FRAMELINE`,
`PACK`, `UNPACK$`, `WINDOW`, `PROFILE`, and `TLS`, is a name of
`MP3.BAS`.

**The size and the speed.** nice_cpu's quick instructions (V3.5) make
the core 25,908 words, where 28,277: 10.6K of code, where 13.0K, and
the same 15.3K of memory. The decoder takes the same instructions to
within 0.03 %: decbench on SIN.MP3 25.39M a second, and on N320.MP3
27.94M, with V4.0 and V3.3 alike.

**On the board**, a MEGA65 R6 with NiceMonMEGA65 V4.0.1,
`make board-test` passed: every file in real time, with no underrun.
The share of Play and the CPI of each file are those of V1.1, 64 % and
1.77 for SIN.MP3, and 73 % and 1.89 for N320.MP3; S16.WAV's CPI is
2.52, where 2.54. LOAD took 1564 ms, where 1721, for the smaller
core. After `make board-install`, `RUN "/MP3"` showed V2.0's browser,
and played a song of the folder `mp3` from it, 27 s of it while the
link watched. The R3 was not tried.

## 2026-12-13: nice_cpu and NiceMonMEGA65 V3.3 (V1.1)

V1.0's files pass all of its tests with V3.3 unchanged: none of BASIC's
new keywords is a name of `MP3.BAS`. The decoder takes the same
instructions, 26.4M and 27.7M a second for the excerpts at 128 and
320 kbit/s. `.ALIGN 2` makes the core 28,277 words, where 28,057. The
decoder has no floats, so the faster FPU does nothing for it.

**The 32 rows** go to the list, 22 rows where 18. No register tells the
rows, so `MP3.BAS` asks entry 2 of the dispatch table for its version,
`USR(4)`, which is 1.10 from V3.2 on. Measured in
niceemu, on the folder Vast of 30 files: reading and sorting it takes
365K instructions, and the title and the 22 full rows 662K, 13 ms at a
CPI of 2. Step 3's 389K was for 8 names and 10 empty rows.

**The speed of the board in the tests.** `--step-rate N` of niceemu
counts N steps a second, so the tests play MP3 files in real time, where
`--step-time` is 1 MIPS. The rate is 50 MIPS, 100 MHz at a CPI of 2;
the board's CPI in Play was 1.57 to 1.89 for the MP3 files (step 5). At
that rate all the streams of `mp3.bas` play with no underrun, and so do
the five tracks of the folder Jazz in the browser, the test `real`. It
does not model the wait for the SD card, so `make board-test` still has
the last word.

**On the board**, a MEGA65 with NiceMonMEGA65 V3.3.1, `make board-test`
passed: every file in real time, with no underrun. The share of Play
and the CPI of each file are those of V1.0 (2026-12-02, below), 64 % and
1.77 for SIN.MP3, and 73 % and 1.89 for N320.MP3. LOAD took 1721 ms,
where 1708. The test plays the files through the core; the browser's
32 rows were tested in niceemu alone.

**Not taken:**

- `ON FRAME GOSUB`, to call Play in place of the lines in the long
  loops. A Play that takes longer than a frame, as when the FIFO fills,
  would leave BASIC one statement between two calls, and the keys would
  wait; the check costs each statement some 9 steps too.
- `KEY(N)`, to tell SHIFT with a cursor key for the seek of 60 seconds.
  It tells what is held now, not at the key that `GET` gives, which may
  have waited among the keys typed ahead. `<` and `>` stay.

## 2026-12-02: the core on the board (step 5)

`make board-test ETH=192.168.1.67`, on a MEGA65 with NiceMonMEGA65
V3.1: every file played in real time, with no underrun. board.bas
counts the cycles and the instructions of each call of Play with the
board's counters, and the time with `TI`:

| File | Seconds | Play, of the processor | CPI in Play |
|---|---|---|---|
| SIN.MP3, 44.1 kHz joint stereo, 128 kbit/s | 8.2 | 64 % | 1.77 |
| HE44.MP3, 44.1 kHz mono, VBR to 320 kbit/s | 10.7 | 56 % | 1.75 |
| M2.MP3, MPEG-2, 22.05 kHz stereo, 96 kbit/s | 10.1 | 45 % | 1.57 |
| N320.MP3, LAME's pink noise, stereo, 320 kbit/s | 20.0 | 73 % | 1.89 |
| N128.MP3, the same, VBR (-q:a 2) | 20.0 | 68 % | 1.82 |
| N128.MP3 from second 15 | 5.1 | 67 % | 1.82 |
| S16.WAV, 44.1 kHz 16-bit stereo | 10.0 | 59 % | 2.54 |

`LOAD "MP3TEST/MP3CORE.BIN"` took 1708 ms.

After `make board-install`, `RUN "MP3"` on the board browsed a folder
of five songs and played them: it works.

The CPI of the decoder is below pipecycles.py's 1.96, yet the share is
above the estimate of step 4, 55 to 61 %. The card is the difference:
S16.WAV, which decodes nothing, takes 59 % for its 176 KB a second,
about 330 cycles a byte against the 46 instructions of niceemu, as the
monitor waits for the SD card. At 320 kbit/s, 40 KB a second, that is
some 13 % of the processor. The share counts the cycles inside Play
alone, so BASIC has the rest: 27 % at the worst, about 25 ms of each
93 ms of the FIFO. A faster read of the card, in bigger blocks, is the
first thing to try if the browser needs more.

LOAD takes 1.7 s, against 0.9 s from niceemu's instructions at a CPI
of 2: BASIC's LOAD reads the card a byte at a time too.

## 2026-12-02: the decoder in the core (step 4)

**The bytes of the file.** mon_fs_read writes a byte a word through
the address it is given. The core gives it the address of its buffer
of bytes in the byte window of DEVICES.md §9, 0x20000000 and 4 times
the word address that mon_words gives, and the byte in the word. So
each word that the monitor writes is one byte of the buffer, and the
decoder reads the bytes where they land, with no copy. The buffer is
16 KB, filled again below 8 KB, as decbench's, so that a frame of a
free format, 2304 bytes, and the headers after it are always there.

**Measured** in niceemu, in instructions, playing the excerpts of
step 1 through the core, from BASIC's loop of Play, with underruns, so
that it never waits:

| File | Instructions a second | Of 100 MHz, at CPI 1.96 |
|---|---|---|
| A song, 128 kbit/s, 30 s | 28.0 M | 55 % |
| The same at 320 kbit/s | 31.1 M | 61 % |

The decoder alone took 26.1M and 27.7M for such songs (step 1). The
rest is the reading of the card, about 46 instructions a byte, 0.7M a
second at 128 kbit/s and 1.8M at 320 kbit/s, and the samples into the
FIFO, about 0.7M. The CPI of the decoder stands for all of it.

**The size.** The core has 28,057 words, from 0x16000 to 0x1CD98:
12.8K of code and 15.3K of memory, of which 2.1K are the tables and
13.2K the stack and what starts as 0. 3,687 words are left below
0x1DC00. LOAD takes about 43M instructions, 0.9 s on the board, of
which the 13.2K words of zeros are some 20M. A LOAD of only the words
that are not 0 at the start would need core_init to clear the memory
that C expects as 0; it is left for when the time matters.

**Seek.** The first frames after a seek do not play: those whose bit
reservoir starts before the frame of the seek, up to 511 bytes back,
which are 3 frames at 64 kbit/s and 48 kHz. The test of the core
lands, for each of its three seeks, within 4 frames after the frame
that the core's arithmetic gives. A test that looks for the samples
after a seek in the stream needs a stream that does not repeat:
l3-he_48khz and l3-he_32khz repeat every 576 samples, so the test
uses l3-test45 and l3-test46, which are MPEG-2 at 22.05 kHz.

## 2026-12-02: MP3.BAS, the browser (step 3)

**What BASIC V3.1 takes.** Four things shaped the program:

- `HIMEM =` does a `CLR`, so every variable that the program reads
  before it sets it is an `Undefined variable`. `PROCSETUP` sets them
  all first.
- A string argument of a statement has 80 characters at most, so
  `DOPEN#` and `DIR$` take no longer path. The core takes 255, through
  `POKE`. So a file whose path is longer plays, but shows no tag, and a
  folder whose path is longer cannot be listed.
- SHIFT with CRSR← or CRSR→ gives the other cursor key, as on the C64,
  so it cannot be the seek of 60 seconds that the README planned;
  `<` and `>` are. And a letter key cannot both jump to a name and be a
  command: the small letters are the commands, and a capital or a digit
  jumps.
- `DIR$` gives no attributes, so a hidden file is shown, unless its
  name starts with a dot.

**Work while a track plays.** A state machine for the long work, as the
README first planned, is not needed. The loops of the reading of a
folder, of its sort, and of the reading of a tag call Play themselves
every 20 ms of `TI`, and keep only the end of the track for the main
loop. The sort moves the indexes of an array of whole numbers, not the
strings, so that it makes no garbage of strings. While a track plays,
BASIC reads no tag, so it needs only one handle besides the core's, for
`DIR$`.

**Measured** in niceemu, in instructions, on the card of the tests,
with an instrumented copy of the program:

| What | Instructions | On the board, at CPI 2 |
|---|---|---|
| `LOAD "MP3CORE.BIN"`, 4,781 words | 7.34M | 0.15 s |
| Reading and sorting Jazz, 8 names | 65K | 1.3 ms |
| Drawing the title and the 18 rows of the list | 389K | 7.8 ms |

`LOAD` takes about 1,540 instructions a word, so a core of 30K words
would take some 46M, about 0.9 s. A row of the list is about 21K
instructions, most of it in `FNKIND`, which puts the extension in
capitals a character at a time. The CPI of 2 is a guess for BASIC's
code; pipecycles.py measured 1.96 for the decoder's.

**The tests.** niceemu gives the program its whole input at once.
BASIC moves a byte of it into its 31 keys typed ahead every 64
statements, and drops the bytes that come while the 31 wait. So
`tests/bas/keys.py` puts 150 bytes of CTRL-A after each key, which
`MP3.BAS` takes as no key, and a long piece of work drops only those.
Each byte of CTRL-A is a round of the main loop, some 5 to 10 ms of
niceemu's time with `--step-time`, so the padding is the clock of a
test too: the `wait:N` of a script is N rounds. The tests stop with
CTRL-X, which halts the core when `MP3.CFG` has the line `TEST`, so
that niceemu prints the screen.

## 2026-12-02: the core without the decoder (step 2)

**The build.** The core is C, `src/core/core.c`, translated by
nicewasm as a library module, `--library core`, rather than by
nicebuild as a program. A program has start-up code, which clears its
memory and runs `main`; the core is called again and again through
`USR`, and keeps its state between the calls. A library module has
neither: its functions get the labels of their names, and its memory is
in the image. `src/core/core.nasm` puts the jump table first, at
`0x16000`, and defines the two vectors that the runtime library jumps
through, which a program's start-up code would. The monitor's stubs,
`mon.nasm` and `mon_c.nasm`, come from NiceMonMEGA65 V3.1. nicewasm
reserves a library module's memory only up to its last data segment,
but C's zeroed static data lies after that, up to `__heap_base`, so
`tools/heap_base.py` reads that value from the module, and the Makefile
passes it to `--memory-bytes`. The core is 4,781 words, from `0x16000`
to `0x172AC`.

**The time in niceemu.** With `--step-time`, niceemu counts a step as a
microsecond, so the emulated machine runs at 1 MIPS, about 50 times
slower than the board. A 16-bit stereo file at 8000 Hz then runs dry 8
times: it needs 1.8M instructions a second. The test plays files at
2000 Hz, which it keeps up with, and checks every sample.

**The cost of a WAV file.** Counted in niceemu around each call of Play,
with `--step-time`, for 2 seconds of 44.1 kHz 16-bit sound:

| File | Instructions | A second of sound | Share of 100 MHz at CPI 1.96 |
|---|---|---|---|
| Stereo | 20.2M | 10.1M | 20 % |
| Mono | 11.3M | 5.7M | 11 % |

One call of Play with a read of 2048 bytes and 512 stereo samples to
the FIFO took 117,836 steps; the read alone 94,769. So the monitor's
`mon_fs_read` costs about 46 instructions a byte, and the core about 45
a stereo sample, for the conversion, the volume, and the write to the
FIFO. The read is the monitor's, and the core cannot make it cheaper.
For an MP3 file at 320 kbit/s, 40,000 bytes a second, it is 1.8M
instructions a second, about 4 % of the processor, on top of the
decoder. The CPI of 1.96 is the one that pipecycles.py estimates for
the decoder, not for this code.

**The room.** The decoder's bench is 29,925 words, with a NICE stack
and buffers that the core will not need. The core at `0x16000` has
`0x7C00` words, 31,744, up to `0x1DC00`, which a `LOAD` keeps free for
the stack. So the core with the decoder fits, but with little to
spare; a lower `CORE` is a change of one line in `core.nasm`, and of
`MP3.BAS`'s `HIMEM`.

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
