# nice_mp3

An MP3 player for the NICE platform.

It runs on the MEGA65, R3 and R6, under
[NiceMonMEGA65](https://github.com/MJoergen/NiceMonMEGA65). It browses
the folders of the SD card, and plays the MP3 files in them.

> **Status: a proposal, at step 1 of [the plan](#the-plan).** The
> decoder is written, in C, and measured: it keeps up with 44.1 kHz
> stereo in about half of the processor's time ([LOG.md](LOG.md)). The
> rest of this README describes the program as planned: the user
> interface, how the work is split between BASIC and machine code, and
> the steps to get there. It is here to be argued with. Where it says
> "is" of anything but the decoder, read "would be".

## What it needs

- A MEGA65, R3 or R6, with a NiceMonMEGA65 release that has three
  things, none of which is released yet:
  - nice_cpu's sample player
    ([DEVICES.md §12.7](https://github.com/MJoergen/nice_cpu/blob/main/doc/DEVICES.md#127-sample-player)),
    which comes with V3.1. nice_cpu V3.1 is released (2026-11-30), and
    its `niceemu` already has the sound.
  - `USR`, a quiet call of machine code that gives a result
    ([NiceMonMEGA65#179](https://github.com/MJoergen/NiceMonMEGA65/issues/179)).
  - BASIC's data files and `DIR$`
    ([NiceMonMEGA65#180](https://github.com/MJoergen/NiceMonMEGA65/issues/180)).

  This README assumes that both issues are accepted as proposed.
- A FAT32 SD card with the folder `NICE` in its root. The ROM reaches
  only the files inside `NICE`, so the music goes there too, such as
  `NICE/MUSIC/`.
- Speakers on the MEGA65's audio jack, or a monitor that plays HDMI
  audio, whichever the V3.1 core sends the sound to.

## Installing

On a PC, copy the two files of a release into `NICE`, and the music
into a folder below it:

    NICE/MP3.BAS          the program, in BASIC
    NICE/MP3CORE.BIN      the decoder and the player, in machine code
    NICE/MUSIC/...        your MP3 files, in folders as you like

The program writes one file of its own, `NICE/MP3.CFG`, with the
folder, the volume, and the modes of repeat and shuffle, so that the
next start goes on where the last one stopped.

At BASIC's `READY.` on the MEGA65:

    RUN "MP3"

`MP3.BAS` lowers `HIMEM`, loads `MP3CORE.BIN` above it, and opens the
browser in the folder of `MP3.CFG`, or the first time in `NICE/MUSIC`,
or in `NICE` when there is no such folder.

## The screen

The screen is NiceMonMEGA65's 80 columns by 28 rows. It has three
parts: a title row with the folder, the list of the folder, and a
panel at the bottom with the track that plays and the keys. The list
and the panel are on the screen together, so the browser works while
a track plays.

The browser, while a track plays:

```
 nice_mp3 V0.1                                          NICE/MUSIC/Miles Davis
 ▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀
   ..                                                                   <DIR>
   Bonus tracks/                                                        <DIR>
 ♪ 01 So What.mp3                                                     21.4 MB
   02 Freddie Freeloader.mp3                                          22.3 MB
 > 03 Blue in Green.mp3                                               12.9 MB
   04 All Blues.mp3                                                   26.6 MB
   05 Flamenco Sketches.mp3                                           22.0 MB
   cover.jpg                                                          88.1 KB






 ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄
 PLAYING  01 So What.mp3
          Miles Davis - Kind of Blue (1959)
          ██████████████▌                                        2:13 / 9:22
          MPEG-1 Layer III  320 kbit/s  44.1 kHz  stereo      volume ████▌
 ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄
 ↑↓ choose  RETURN play/open  DEL back  SPACE pause  ←→ seek  N P next/prev
 + - volume  R repeat  Z shuffle  H help  Q quit
```

- `>` is the cursor, a row with another background color. `♪` marks
  the track that plays. (The font has no `♪`; it is a glyph of the
  font RAM that the program loads, or a plain `*`.)
- The list shows the folders first, then the files, each by name. A
  name is the long name, up to 66 columns, and cut with `...` beyond.
  A character outside ASCII shows as `?`, as the ROM gives it.
- Files that are not MP3 files are shown dimmed, and RETURN on one does
  nothing. Hidden files and folders, and those whose name starts with a
  dot, are not shown.
- The panel shows the title and the artist from the file's ID3v2 tag,
  or the file's name when it has none, the time played and the length,
  and the format. The length of a file with a variable bit rate comes
  from its Xing or VBRI header, or else is estimated, and shown as
  `~9:20`.
- With nothing playing, the panel shows the file under the cursor: its
  tag and format, read when the cursor stops on it.
- An error is shown in the panel's top row, in red, such as
  `Not an MP3 file`, `File error 26, the FAT is damaged`, or
  `Too slow: 2 underruns`, and the next key clears it.

## The keys

| Key | What it does |
|---|---|
| ↑ ↓ | Moves the cursor. |
| Page Up, Page Down | Moves the cursor by a page. On the MEGA65 these are CTRL and MEGA with CRSR↑ and CRSR↓. |
| HOME | Moves the cursor to the first row. |
| A letter or digit | Moves the cursor to the next name that starts with it. |
| RETURN | Opens the folder under the cursor, or plays the file. Play goes on with the next files of the folder. |
| DEL | Goes back to the folder above, with the cursor on the folder just left. In `NICE` it does nothing. |
| SPACE | Pauses the track, or goes on with it. |
| S | Stops the track. |
| ← → | Goes back or on 10 seconds in the track. With SHIFT, 60 seconds. |
| N, P | The next or the previous track of the folder. P after the first 3 seconds of a track starts it again. |
| + - | The volume, in 16 steps. |
| R | Repeat: off, the folder, or the track. |
| Z | Shuffle the folder's tracks, on or off. |
| H | A page of help over the list. Any key leaves it. |
| Q | Stops the sound, writes `MP3.CFG`, clears the screen, and returns to BASIC's `READY.`. |

The keys work while a track plays. The track plays on while the
browser shows another folder, and N and P then follow the folder that
the track is in.

## What it plays

Release 1 plays MP3 files only:

- MPEG-1 Layer III, at 32, 44.1, and 48 kHz, mono, stereo, joint
  stereo, and dual channel, at a constant or a variable bit rate, up to
  320 kbit/s.
- An ID3v2 tag at the start is read for the title, the artist, the
  album, and the year. Other frames of the tag, and pictures, are
  passed over. An ID3v1 tag, in the last 128 bytes of a file, needs a
  `SEEK`, which #180 leaves open; without it, a file with only an
  ID3v1 tag shows its name.
- MPEG-2 and MPEG-2.5 Layer III, the half and quarter rates of 8 to
  24 kHz, as the decoder is minimp3's, which has them. MPEG-2 is tested
  on conformance streams; MPEG-2.5 shares its code, but has no stream
  in the tests. Layers I and II are not planned.


## Can it be written in BASIC?

Most of it can: everything but the decoding and the feeding of the
sound.

**BASIC does the user interface.** NiceMonMEGA65's BASIC has what a
browser needs: `PRINT` with the cursor placed by `CURSOR`, colors by
`FOREGROUND` and `BACKGROUND`, keys by `GET`, which does not wait,
strings with `MID$` and `INSTR`, `PROC` and `FN` with `LOCAL`,
`DO`/`LOOP`, and the block `IF`, so the program can be structured. A
statement takes 3 to 10 µs on the board (BASIC.md, "The benchmarks"),
so redrawing a row is well under a millisecond, and a page of 20 rows,
each a `PRINT` of a string of the list, a few milliseconds. `TI` gives
the time in microseconds.

**BASIC reads the folders and the files** (#180):

- **A folder** is a loop of `DIR$`, which gives each name, a folder's
  with a `/` after it, into an array of strings, sorted in BASIC. A
  shell sort of 200 names is some 3000 comparisons, a few tenths of a
  second at worst. The list holds up to 500 names.
- **A file's size** is `LOF`.
- **A tag** is read with `GET#` and `BGET`. An ID3v2 tag starts with
  10 bytes: `ID3`, the version, the flags, and its size in four bytes
  of 7 bits each, which `AND` and `<<` put together. Its frames follow,
  each with an ID of four characters and a size; BASIC keeps `TIT2`,
  `TPE1`, `TALB`, and `TYER` or `TDRC`, and stops once it has them.
  There is no `SEEK` yet, so a frame passed over is read and dropped,
  byte by byte. A picture of 100 KB before the title would take a
  second or more, so BASIC gives up on a tag after 4 KB, and the panel
  shows the file's name.
- **The format** is in the first frame's header after the tag: 4
  bytes of bit fields, for the version, the layer, the bit rate, the
  rate, and the mode, which `>>` and `AND` take apart. A Xing or VBRI
  header in that frame gives the number of frames of a VBR file, and
  so its length; a CBR file's length is its size over its bit rate.
- **`MP3.CFG`** and, later, playlists are text, written with `PRINT#`
  and read with `LINE INPUT#`.

**BASIC cannot keep the sound going.** The sample player's FIFO holds
4096 samples: 93 ms at 44.1 kHz, three and a half frames of an MP3
file. nice_cpu V3.1 has no interrupts, so whoever runs must put the
next frame's samples into the FIFO before it runs empty. Decoding a
frame is far too slow in BASIC, so the decoder is machine code, and so
is the reading of the MP3 data while a track plays.

**Decoding is the hard part, and the one real risk.** A rough count
for 44.1 kHz stereo: about 2 million multiplications a second (the
synthesis filter bank is most of them, about 16 for each output
sample), plus the Huffman decoding of about 88 000 coefficients a
second. nice_cpu multiplies through its math unit, which takes a few
instructions for each product. Floats are no way out: the FPU takes
some 20 cycles for a `MUL`, so the decoder is in fixed point. Measured
(step 1, [LOG.md](LOG.md)): the decoder in C, as nicebuild translates
it, takes about 26 million instructions a second of 44.1 kHz stereo at
128 kbit/s, and 28 million at 320 kbit/s. At an estimated 1.96 cycles
an instruction, that is 51 to 54 % of the processor at 100 MHz, and 59 %
for the slowest frame.

So the split is:

| Part | Language | What it does |
|---|---|---|
| `MP3.BAS` | BASIC | The screen and the keys; the folders, with `DIR$`; the tags, the format, and the length, with `GET#` and `BGET`; the play order (next, previous, repeat, shuffle); the panel; the errors; and `MP3.CFG`. All but the decoder. |
| `MP3CORE.BIN` | C translated by nicebuild, and NICE assembly where the measurements call for it | Opening a track, decoding its frames, feeding the sample player, pause, seek, and volume. |

The decoder is C, built for the host as well as for NICE, as
nice_chess's engine is, so that the host can test it against a
reference decoder. It is minimp3 (CC0) in fixed point, in
`src/decoder/`, and the NICE build gives the host build's samples to
the bit. Its hot loops can then be rewritten in assembly as the
measurements say: the synthesis filter bank is half of the time, the
IMDCT a fifth, and the Huffman decoding a few percent.

### How the two talk

`MP3.BAS` sets `HIMEM`, such as `HIMEM = 0x16000`, and `LOAD`s
`MP3CORE.BIN` above it. Step 1 below decides the address. The core,
which is the decoder alone, needs some 30K words for its code, its
tables, and its buffers, and BASIC keeps the rest, about 55K words, for
its program, the list of names, and its strings.

The core has a table of jumps at its start, at fixed addresses,
written `CORE + n` below, and BASIC calls them with `USR` (#179),
with the arguments in R1 to R4 and the result in R1. Nothing is
printed, and the screen, the cursor, and the font stay as BASIC set
them.

| Call | What it does |
|---|---|
| `USR(CORE)` | Init: finds the sample player and resets it. → the version of the core, or -1 when there is no sample player. |
| `USR(CORE + 1, A)` | Open: opens the file whose path is at `A`, one character a word up to a 0 word, as the monitor takes a name, and finds its first frame. → the rate in Hz, or a file error, which is negative. |
| `USR(CORE + 2)` | Play: decodes and plays until the FIFO is full, or until about 50 ms have passed. → the seconds played, -1 at the end of the track, or an error. |
| `USR(CORE + 3, P)` | Pause with `P` 1, and play on with 0. |
| `USR(CORE + 4, S, N)` | Seek to the second `S`. `N` is the number of frames from the Xing header, which BASIC read, or 0 for a CBR file. |
| `USR(CORE + 5, V)` | The volume, 0 to 15, by which the core scales the samples. |
| `USR(CORE + 6)` | Stop: closes the track, and resets the sample player. |

The path for Open is the one string that goes by `POKE`, a loop over
`ASC(MID$(P$, I, 1))`, once a track.

While a track plays, BASIC's main loop is:

```
DO
  T = USR(CORE + 2)
  IF T < 0 THEN PROCEND(T): EXIT
  IF T <> SHOWN THEN SHOWN = T: PROCTIME(T)
  GET K: IF K THEN PROCKEY(K)
LOOP
```

Each round must end well within the FIFO's 93 ms. With a decoder at
70 % of the time, BASIC has some 25 ms a round: enough for a key, a
redraw of the list, and the tag of the file under the cursor, as long
as each is done in pieces. A tag that is slow to read, or the reading
of a large folder, is spread over the rounds, a few entries or a few
hundred bytes a round, so that the sound never runs dry.

**The handles.** The monitor has two handles for files. While a track
plays, the core holds one. BASIC has the other, for one thing at a
time: a `DIR$` listing, until it gives `""`, or a `DOPEN#` of a tag, or
of `MP3.CFG`, until its `DCLOSE#`. So BASIC never lists a folder and
reads a tag at once, and holds nothing open across `LOAD` at the
start.

## Later

- **Downloading.** Fetching an MP3 file from a web server onto the
  card. BASIC's `HTTP$` gives a page's text, up to 255 characters, so
  the download is a call of the core, on the monitor's TCP and DNS
  routines, which writes the file with `fs_write`. BASIC asks for the
  URL and shows the progress. Internet radio, an MP3 stream over HTTP,
  is the same with the decoder in the loop instead of the card, if the
  network and the decoder together keep up.
- **Other formats.** WAV is the easy one: no decoding, and it is the
  first thing the core plays anyway (step 2 below). A tracker module
  (MOD) is cheap. Ogg Vorbis and AAC are larger decoders than MP3, and
  their cost would need measuring first. FLAC needs no multiplications
  to speak of, but more bytes from the card a second.
- **Playlists**, as `.m3u` files: read with `LINE INPUT#`, and saved
  with `PRINT#` from the order that is playing. They are BASIC alone,
  and may come in release 1.
- **ID3v1 tags and fast tags**, once #180's `SEEK` comes: the last 128
  bytes of a file, and a jump over a picture in an ID3v2 tag.

## The plan

1. **Measure the decoder.** Done: minimp3 in fixed point, built for
   the host and for `niceemu`, within ISO 11172-4's full accuracy on
   its conformance streams, at about half of the processor's time for
   44.1 kHz stereo ([LOG.md](LOG.md), 2026-12-02). So 44.1 kHz stereo
   is in reach in C, and the fallbacks, a synthesis at 22.05 kHz or
   mono, are not needed.
2. **The core without the decoder.** Init, Open, Play, and Stop for a
   WAV file through the sample player, tested in `niceemu` with
   `--wav`, and on the board when V3.1 is there.
3. **`MP3.BAS`**, the browser, the tags, and the panel, on the core of
   step 2. It needs #179 and #180; until they are in a release, it
   runs in `niceemu` on a build of NiceMonMEGA65 with them.
4. **The decoder in the core**, with seek and the volume.
5. **Release 1.**

## Building and testing

As in nice_chess: `make deps` fetches nice_cpu at the pinned tag,
`V3.1`, with its translator, runtime, and `niceemu`, and minimp3 at a
pinned commit, with the conformance streams of its `vectors/`, into
`deps/`. They need git, curl, Python 3, clang with the wasm32 target,
and a C compiler for the host. `make test` runs:

- the host build of the decoder on the 15 conformance streams of Layer
  III, MPEG-1 and MPEG-2, against their reference output, within
  ISO 11172-4's full accuracy: no sample more than 2 steps off, and an
  RMS error below 0.289 steps;
- the same with UBSan's checks of overflow, which stop at the first;
- the NICE build in `niceemu` on six of the streams, whose samples must
  be the host build's, by their hash.

`make bench FILE=x.mp3` decodes a file in `niceemu` and prints the
instructions, per frame and per second of sound. Speed is measured in
`niceemu`'s instructions, which are the same on every run, and stated
as a share of the processor's time on the board, through the cycles
that nice_cpu's `bench/pipecycles.py` estimates.

Still to come, with the core and `MP3.BAS`: `make size`, which checks
the core against its room above `HIMEM`; the `niceemu` tests of the
core, which play short files to a WAV file with `--pcm-wav` and compare
that; and the `niceemu` tests of `MP3.BAS`, on a card image with
folders, long names, and files with and without tags, which type keys
and compare the screen. The board targets need a MEGA65 with that
NiceMonMEGA65 and `ETH=IP`, as nice_chess's do.

## Open questions

1. Does the decoder fit in real time at 44.1 kHz stereo (step 1)?
   Yes, in C, at 51 to 59 % of the processor ([LOG.md](LOG.md)). Its
   cycles are estimated by a model of the pipelined core, not yet
   counted on the board.
2. Is BASIC's time between two calls of Play enough while it reads a
   large folder or a slow tag, or does the list need a smaller page
   of work per round?
3. How long does `LOAD "MP3CORE.BIN"` take? A `.bin` file is text, a
   line for each word, so a core of 30K words is about 500 KB to read
   and parse.
4. Where should the music live: anywhere under `NICE`, as above, or
   should the ROM's folder be widened for this program?
5. Is one screen, with the list and the panel together, better than a
   separate "now playing" screen?
