# CLAUDE.md

nice_mp3 is an MP3 player for the NICE platform, under NiceMonMEGA65 on
the MEGA65: a browser in BASIC (`MP3.BAS`) and a decoder and player in
machine code (`MP3CORE.BIN`). README.md is the plan; steps 1 to 5, the decoder, the core,
`MP3.BAS`, the decoder in the core, and release 1, V1.0, are done, and
V1.0 works on a MEGA65. V1.1 is for NiceMonMEGA65 V3.2 to V3.5, and
V2.0 for V4.0 and later, whose programs start at 0x40000; V2.0 works
on a MEGA65 R6.

## Layout

- `src/decoder/`: the decoder, C with no floating point, no malloc, and
  no I/O, so the same files build for NICE and for the host.
  `mp3dec.c` is minimp3 (CC0) in fixed point, function by function;
  `mp3tab.h` is written by `tools/mktables.py` (`make tables`);
  `huffman.h` is minimp3's tables, unchanged.
- `src/core/`: the core, `MP3CORE.BIN`: `core.nasm`, the jump table at
  `CORE` (0x4E000) and the runtime's vectors, then `core.c` and the
  decoder, translated as nicewasm's library module `core`, so that its
  state lasts from one `USR` call to the next; `core.h` has its
  results. The calls are the README's table, "How the two talk".
  `make core` fails when the core reaches BASIC's default HIMEM,
  0x5C800.
- `src/MP3.BAS`: the browser, in NiceMonMEGA65's BASIC: the folders,
  the tags and formats, the panel, the keys, the play order, and
  `MP3.CFG`. Variables avoid BASIC's keywords (`IP`, `ON`, `PI`, `TI`,
  `VER`, `VOL`, `ER`, `EL`, `DS`); `basic/README.md` of NiceMonMEGA65 is
  its reference.
- `src/bench/decbench.c`: decodes a file from the console and counts the
  instructions of each frame on NICE; on the host it prints the same
  hash of the samples, with the counts 0.
- `tools/`: `decode.c` decodes a file to raw samples on the host, with
  our decoder, or minimp3 with `-DREF`; `pcmcmp.py` compares two files of
  samples; `mktables.py` writes `mp3tab.h`; `heap_base.py` reads a wasm
  module's `__heap_base`, the size of the core's memory.
- `tests/bas/`: `MP3.BAS`'s tests: `card.py` makes the card, each
  `NAME.keys` is a script of keys that `keys.py` turns into the input,
  `NAME.expected` the screen at its end, `check.py` checks the samples
  of `play`, and `quit.cfg` the `MP3.CFG` of `quit`.
- `tests/core/`: the core's test: `card.py` makes the card image,
  with WAV files and MP3 files made of conformance streams, `play.bas`,
  `none.bas`, and `mp3.bas` are typed into BASIC, `*.expected` are
  their screens, and `check.py` checks the samples played, those of
  `mp3.bas` against `build/decode`.
- `tests/board/`: the board's test: `files.py` makes its files,
  `board.bas` plays them on the board, and `check.py` checks what it
  prints.
- `src/basic/`: the player in BASIC alone, `MP3PURE.BAS`, for
  NiceMonMEGA65 V4.2 and later: `mp3dec.bas`, `mp3dec.c` stage by stage,
  whose procedures are compiled; `mp3tab.bas`, its tables, written by
  `tools/mkbastab.py`; and `player.bas`, `core.c` in BASIC.
  `tools/mkbasic.py` joins them with `src/MP3.BAS`, whose `USR` calls
  become procedures, so a change of the browser is a change of both. It
  writes the text as `LIST` shows it with `LISTO 7`, renumbered: a comment
  that is not indented starts a section, `REM ##`. In a procedure, an
  `ENDPROC` inside an `IF` goes on the line of an `IF`, as `LIST` loses a
  level of its indent otherwise, and hex has no leading zeros.
- `tests/pure/`: its tests. `stream.bas`, `mp3.bas`, `board.bas`, and
  `keys.bas` take the place of the browser's main loop; the last two are
  for the board, with files in `NICE/MP3TEST`.
- `proto/`: `bascomp.py`, the prototype of that `COMPILE`, with its test
  of `mp3dec.bas`; `README.md` there has what it compiles.
- `RELEASE_NOTES.md`: a section a release; `make dist` needs the one
  of `VERSION`, which must be `MP3.BAS`'s `VN$`.
- `tests/vectors.sha256`: the sums of the conformance streams.
- `LOG.md`: investigations (measurements, options weighed), newest
  first, dated.
- `deps/` (fetched by `make deps`) and `build/` are not in git.
  `deps/nice_cpu-TAG` is nice_cpu at the pinned tag: the translator
  (`translator/nicebuild.py`), the runtime and libc, the docs of the CPU
  and its devices (`doc/ISA.md`, `doc/DEVICES.md`), and the cycle model
  (`bench/pipecycles.py`). `deps/NiceMonMEGA65-TAG` is the board's
  repository at `NICEMON_TAG`, a release that pins nice_cpu's tag: the ROM (`build/rom_test.bin`, which
  `make deps` builds), the monitor's header and stubs (`monitor/mon.h`,
  `mon.nasm`, `mon_c.nasm`), and BASIC's docs (`basic/README.md`).
  `deps/minimp3` is the reference decoder, and `deps/vectors` its
  conformance streams.

## Commands

    make                # help: the targets
    make deps           # nice_cpu, niceemu, minimp3, and the streams into deps/
    make core           # build/MP3CORE.BIN
    make -j test        # host, UBSan, NICE, core, and MP3.BAS tests; run after every change
    make bench FILE=x.mp3   # instructions of decoding a file in niceemu
    make pure           # build/MP3PURE.BAS, the player in BASIC alone
    make -j pure-test   # its tests; PURE_NICEMON=DIR, a checkout of NiceMonMEGA65 V4.2
    make -j proto-test  # mp3dec.bas under the prototype of COMPILE
    make dist           # build/dist/nice_mp3-VERSION.tar.gz
    make board-test ETH=IP  # the core on the MEGA65 (TCP=PORT: niceemu --link)

## Conventions

- The decoder must give the same samples on NICE and on the host, to the
  bit: `make test` compares their hashes. Keep it integer only; check
  the `.nasm` of a NICE build for `f32` and `f64` after a change.
- A sample is int32 with FRAC (26) fraction bits; a product with a
  constant is `mulh`, the high word, which the translator makes a read
  of the math unit's `SMUL_HI`. FRAC 29 overflows in `l3-si_huff`; see
  LOG.md before changing it.
- The host build must stay within ISO 11172-4's full accuracy on every
  conformance stream (`MAX_RMS`, `MAX_DIFF` in the Makefile).
- The core runs under the monitor: its test runs niceemu on the ROM,
  with the card as `--sd0` and BASIC typed with `-i`, and BASIC
  `LOAD`s the core from the card, as on the board. With `--step-time`
  niceemu runs at 1 MIPS, 50 times slower than the board, so its tests
  play files at rates it keeps up with. The tests that decode MP3 in
  real time run with `--step-rate 50000000`, `BOARD_RATE` in the
  Makefile, and fail on an underrun; only `make board-test` has the
  card's real speed.
- A test of `MP3.BAS` is a script of keys and the screen at its end.
  A new `.expected` is checked by hand before it is kept. The padding
  of CTRL-A after each key is the test's clock (LOG.md), so a script
  that waits for a track counts rounds, not seconds.
- Speed is measured in niceemu instructions, which are deterministic.
  Report figures as instructions, and as a share of the board's 100 MHz
  through the CPI that `pipecycles.py` estimates.
- Pins (`NICE_CPU_TAG`, `NICEMON_TAG`, `MINIMP3_COMMIT`, the SHA-256 sums) are raised
  by hand, deliberately, not as a side effect.
- The docs are written in short, plain, factual sentences, and say what
  is true now. Measurements and history go in LOG.md.
- Commit messages: a short subject (`decoder: ...`, `doc: ...`), then
  the why.
