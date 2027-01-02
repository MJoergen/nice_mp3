# nice_mp3

An MP3 player for the NICE platform.

It runs on the MEGA65, R3 and R6, under
[NiceMonMEGA65](https://github.com/MJoergen/NiceMonMEGA65). It browses
the folders of the SD card, and plays the MP3 files in them.

> **Status: V2.0, for NiceMonMEGA65 V4.0 and later, whose programs
> start at `0x40000`. [The plan](#the-plan) of release 1 is done.**
> `MP3.BAS`, the browser, and the core, which plays MP3 and WAV files,
> with seek and the volume, are tested in `niceemu`, and V2.0 works on
> a MEGA65 R6 with NiceMonMEGA65 V4.0.1. There the core plays 44.1 kHz
> stereo in real time, at 320 kbit/s too, in 64 to 73 % of the
> processor's time, as the board counts it ([LOG.md](LOG.md)). V1.1 is
> the release for NiceMonMEGA65 V3.2 to V3.5.

## What it needs

- A MEGA65, R3 or R6, with NiceMonMEGA65 V4.0 or later, which runs
  programs from `0x40000`, where the core's addresses are
  ([NiceMonMEGA65#238](https://github.com/MJoergen/NiceMonMEGA65/issues/238)).
  On an older one `MP3.BAS` says so and ends, and so it does on the
  Nexys4DDR, which has no sample player. V4.0 also has the 32 rows of
  the screen that the browser fills
  ([NiceMonMEGA65#183](https://github.com/MJoergen/NiceMonMEGA65/issues/183)),
  and the three things that the player needs:
  - nice_cpu's sample player
    ([DEVICES.md §12.7](https://github.com/MJoergen/nice_cpu/blob/main/doc/DEVICES.md#127-sample-player)).
  - `USR`, a quiet call of machine code that gives a result
    ([NiceMonMEGA65#179](https://github.com/MJoergen/NiceMonMEGA65/issues/179)).
  - BASIC's data files, `DIR$`, `SEEK#`, and `LOF`
    ([NiceMonMEGA65#180](https://github.com/MJoergen/NiceMonMEGA65/issues/180)).
- A FAT32 SD card with the folder `NICE` in its root. The ROM reaches
  only the files inside `NICE`, so the music goes there too, such as
  `NICE/MUSIC/`.
- Speakers on the MEGA65's audio jack, or a monitor that plays HDMI
  audio, whichever the core of NiceMonMEGA65 sends the sound to.

## Installing

On a PC, copy the two files of a release into `NICE`, and the music
into a folder below it. `make dist` builds the release's archive,
`build/dist/nice_mp3-V2.0.tar.gz`, with the two files, this README,
and the release notes. Without a PC slot, `make board-install
ETH=IP` copies the two files over the board's Ethernet port:

    NICE/MP3.BAS          the program, in BASIC
    NICE/MP3CORE.BIN      the decoder and the player, in machine code
    NICE/MUSIC/...        your MP3 files, in folders as you like

The program writes one file of its own, `NICE/MP3.CFG`, with the
folder, the volume, and the modes of repeat and shuffle, a line each,
so that the next start goes on where the last one stopped. A fifth
line `TEST` is for the tests: it makes CTRL-X halt the core, so that
`niceemu` shows the screen.

At BASIC's `READY.` on the MEGA65:

    RUN "MP3"

`MP3.BAS` lowers `HIMEM`, loads `MP3CORE.BIN` above it, and opens the
browser in the folder of `MP3.CFG`, or the first time in `NICE/MUSIC`,
or in `NICE` when there is no such folder.

### In BASIC alone

`MP3PURE.BAS` is the same player with no machine code: one file, with
the decoder in BASIC, which `COMPILE` turns into machine code at the
start. No release has it yet. It needs NiceMonMEGA65 V4.2, whose
`COMPILE` is fast enough for it
([NiceMonMEGA65#279](https://github.com/MJoergen/NiceMonMEGA65/issues/279)),
and says so on an older one. `make pure` builds `build/MP3PURE.BAS`.
Its
text is what `LIST` shows after `RENUMBER`, with a section for each part.
Copy it into `NICE`, and:

    RUN "MP3PURE"

It loads in 5 s. It has the screen and the keys below, reads and writes
the same `MP3.CFG`, and plays the same samples. It differs in three
things:

- Decoding takes 72 to 87 % of the processor at 44.1 kHz stereo, where
  the core takes 64 to 73 % ([LOG.md](LOG.md)).
- It plays a file only when its path in `NICE` has up to 80 characters,
  as BASIC opens no longer one.
- It has less memory for names: a folder lists up to 500 files, or some
  360 when their names have 40 characters.

## The screen

The screen is NiceMonMEGA65's 80 columns by 32 rows. It has three
parts: a title row with the folder, the list of the folder, and a
panel at the bottom with the track that plays and the keys. The list
and the panel are on the screen together, so the browser works while
a track plays.

The browser, while a track plays:

```
 nice_mp3 V2.0                                          NICE/MUSIC/Miles Davis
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
 ↑↓ choose  RETURN play/open  DEL back  SPACE pause  ←→ < > seek  n p next/prev
 + - volume  s stop  r repeat  z shuffle  h help  q quit
```

- `>` is the cursor, a row with a blue background. `*` marks the
  track that plays; the picture above has a `♪`, which the font does
  not have.
- The list shows the folders first, then the files, each by name. A
  name is the long name, up to 66 columns, and cut with `...` beyond.
  A character outside ASCII shows as `?`, as the ROM gives it.
- Files that are not MP3 or WAV files are shown dimmed, and RETURN on
  one does nothing. Files and folders whose name starts with a dot are
  not shown. `DIR$` does not tell a hidden file, so one without a dot
  is shown.
- The panel shows the title, the artist, the album, and the year from
  the file's ID3v2 tag, or else from its ID3v1 tag, or the file's name
  when it has neither, the time played and the length, and the format.
  The length of a file with a variable bit rate comes from its Xing or
  VBRI header. Without one, it is the size over the bit rate of the
  first frame, and shown as `~9:20` when the second frame has another
  bit rate. A WAV file's comes from its data chunk.
- BASIC takes a path of up to 80 characters for its files and folders.
  So the panel shows no tag of a file whose path is longer, though it
  plays, as the core takes 255, and a folder whose path is longer
  cannot be listed.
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
| CLR/HOME | Moves the cursor to the first row. |
| A capital letter or a digit | Moves the cursor to the next name that starts with it, in either case. The small letters are the commands below, so a letter takes SHIFT. |
| RETURN | Opens the folder under the cursor, or plays the file. Play goes on with the next files of the folder. |
| DEL | Goes back to the folder above, with the cursor on the folder just left. In `NICE` it does nothing. |
| SPACE | Pauses the track, or goes on with it. |
| s | Stops the track. |
| ← → | Goes back or on 10 seconds in the track. Past the end, the next track plays. |
| < > | The same by 60 seconds. SHIFT with ← or → gives the other cursor key on the MEGA65, so it cannot be the 60 seconds. |
| n, p | The next or the previous track of the folder. p after the first 3 seconds of a track starts it again. |
| + - | The volume, in 16 steps of 3 dB. `=` is `+` too. |
| r | Repeat: off, the folder, or the track. |
| z | Shuffle the folder's tracks, on or off. |
| h | A page of help over the list. Any key leaves it. |
| q | Stops the sound, writes `MP3.CFG`, clears the screen, and returns to BASIC's `READY.`. |

The keys work while a track plays. The track plays on while the
browser shows another folder, and n and p then follow the folder that
the track is in. The other control codes and function keys do
nothing.

## What it plays

Release 1 plays MP3 files, and WAV files of PCM of 8 or 16 bits,
mono or stereo, at 1000 to 48000 Hz. The core tells them by their
first bytes, not by their names: a file that starts with `RIFF` is a
WAV file, and any other an MP3 file, if a frame of MPEG audio is found
in its first 16 KB after its ID3v2 tag.

- MPEG-1 Layer III, at 32, 44.1, and 48 kHz, mono, stereo, joint
  stereo, and dual channel, at a constant or a variable bit rate, up to
  320 kbit/s.
- An ID3v2 tag at the start, of version 2.2, 2.3, or 2.4, is read for
  the title, the artist, the album, and the year, in Latin-1, UTF-16,
  or UTF-8, with `?` for a character outside ASCII. Other frames of the
  tag, and pictures, are passed over with `SEEK#`. An ID3v1 tag, in
  the last 128 bytes of a file, gives what the ID3v2 tag does not.
- MPEG-2 and MPEG-2.5 Layer III, the half and quarter rates of 8 to
  24 kHz, as the decoder is minimp3's, which has them. MPEG-2 is tested
  on conformance streams; MPEG-2.5 shares its code, but has no stream
  in the tests. Layers I and II are not planned; Open says so.
- Seek finds the frame of a second from the table of a Xing header,
  from the frames of a Xing or VBRI header, or from the bit rate of a
  file of a constant one. In a file of a variable bit rate with neither
  header, it takes the bytes in a straight line, so it lands about,
  and the time shown after it is the second asked for, not the
  frame's. The first frames after a seek, those whose bit reservoir
  starts before it, are not played.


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
  with a `/` after it, into an array of strings, sorted in BASIC by an
  array of indexes, so that no string moves. A shell sort of 200 names
  is some 3000 comparisons, a few tenths of a second at worst. The list
  holds up to 500 names. The names sort by their bytes, so capitals
  come before small letters.
- **A file's size** is `LOF`.
- **A tag** is read with `BGET` and `SEEK#`. An ID3v2 tag starts with
  10 bytes: `ID3`, the version, the flags, and its size in four bytes
  of 7 bits each, which `AND` and `*` put together. Its frames follow,
  each with an ID of four characters and a size; BASIC keeps `TIT2`,
  `TPE1`, `TALB`, and `TYER` or `TDRC`, and stops once it has them.
  `SEEK#` jumps over the frames it passes over, so a picture before the
  title costs nothing.
- **The format** is in the first frame's header after the tag: 4
  bytes of bit fields, for the version, the layer, the bit rate, the
  rate, and the mode, which `>>` and `AND` take apart. A Xing or VBRI
  header in that frame gives the number of frames of a VBR file, and
  so its length; a CBR file's length is its size over its bit rate.
- **`MP3.CFG`** and, later, playlists are text, written with `PRINT#`
  and read with `LINE INPUT#`.

**Interpreted BASIC cannot keep the sound going.** The sample player's FIFO holds
4096 samples: 93 ms at 44.1 kHz, three and a half frames of an MP3
file. nice_cpu has no interrupts, so whoever runs must put the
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

From NiceMonMEGA65 V4.2 on, compiled BASIC can, and
[`MP3PURE.BAS`](#in-basic-alone) does. `MP3.BAS` runs on V4.0 too, and
its split is:

| Part | Language | What it does |
|---|---|---|
| `MP3.BAS` | BASIC | The screen and the keys; the folders, with `DIR$`; the tags, the format, and the length, with `BGET` and `SEEK#`; the play order (next, previous, repeat, shuffle); the panel; the errors; and `MP3.CFG`. All but the decoder. |
| `MP3CORE.BIN` | C translated by nicebuild, and NICE assembly where the measurements call for it | Opening a track, decoding its frames, feeding the sample player, pause, seek, and volume. |

The decoder is C, built for the host as well as for NICE, as
nice_chess's engine is, so that the host can test it against a
reference decoder. It is minimp3 (CC0) in fixed point, in
`src/decoder/`, and the NICE build gives the host build's samples to
the bit. Its hot loops can then be rewritten in assembly as the
measurements say: the synthesis filter bank is half of the time, the
IMDCT a fifth, and the Huffman decoding a few percent.

### How the two talk

`MP3.BAS` sets `HIMEM = 0x4E000`, and `LOAD`s `MP3CORE.BIN` above it:
`CORE` is `0x4E000`. The core has 25,908 words: 10.6K of code, and
15.3K of memory, which holds the decoder's tables, 2.1K words, its
state and buffers, the buffer of the file, 4K words, and the C stack,
2K words. It must end below `0x5C800`, BASIC's
default `HIMEM` on the MEGA65, below the TLS area of NiceMonMEGA65
V4.0.1, and `make core` checks that; 33,484 words are left. BASIC
keeps the 57K words from `0x40000` to `0x4E000` for its program,
the list of names, and its strings.

The core has a table of jumps at its start, at fixed addresses,
written `CORE + n` below, and BASIC calls them with `USR` (#179),
with the arguments in R1 to R4 and the result in R1. Nothing is
printed, and the screen, the cursor, and the font stay as BASIC set
them.

| Call | What it does |
|---|---|
| `USR(CORE)` | Init: finds the sample player and resets it. → the version of the core, 3, or -1 when there is no sample player. |
| `USR(CORE + 1, A)` | Open: opens the file whose path is at `A`, one character a word up to a 0 word, as the monitor takes a name, and finds its first frame after its ID3v2 tag and its Xing or VBRI frame, or the samples of a WAV file. → the rate in Hz, or an error. |
| `USR(CORE + 2)` | Play: decodes and plays until the FIFO is full, or until about 50 ms have passed. → the seconds played, -1 at the end of the track, or an error. |
| `USR(CORE + 3, P)` | Pause with `P` 1, and play on with 0. → 0. |
| `USR(CORE + 4, S, N)` | Seek to the second `S`. `N` is the number of frames from the Xing or VBRI header, which BASIC read, or 0 for a CBR file; the core reads the header itself too, and takes its own `N` when it found one. → 0, or an error. |
| `USR(CORE + 5, V)` | The volume, 0 to 15, by which the core scales the samples: 3 dB a step, and 0 silent. → 0. |
| `USR(CORE + 6)` | Stop: closes the track, and resets the sample player. → 0. |
| `USR(CORE + 7)` | The underruns of the track: how often the FIFO ran dry before its end. |

`CORE + 8` to `CORE + 15` are kept for more calls. The path for Open
goes at `CORE + 16`, 256 words: it is the one string that goes by
`POKE`, a loop over `ASC(MID$(P$, I, 1))`, once a track.

An error is negative. From -1 to -39 it is the monitor's, of the card
and its files, as NiceMonMEGA65's `doc/PROGRAMMING.md` lists them, such
as -21 for a file that is not there. Play gives -106 for -1, no card,
which would read as the end of the track. The core's own are:

| Error | What |
|---|---|
| -100 | No sample player, or no Init before. |
| -101 | No track is open. |
| -102 | Neither a WAV file nor MPEG audio. |
| -103 | A WAV file that is not PCM of 8 or 16 bits, mono or stereo. |
| -104 | A rate outside 1000 to 48000 Hz. |
| -105 | A WAV file without samples. |
| -106 | No card in the slot, while playing. |
| -107 | MPEG audio of Layer I or II. |

While a track plays, BASIC's main loop is:

```
DO
  T = USR(CORE + 2)
  IF T < 0 THEN PROCEND(T): EXIT
  IF T <> SHOWN THEN SHOWN = T: PROCTIME(T)
  GET K: IF K THEN PROCKEY(K)
LOOP
```

Each round must end well within the FIFO's 93 ms. With the core at
64 to 73 % of the time on the board, BASIC has some 25 ms a round: enough for a key, and
a redraw of the list, about 13 ms ([LOG.md](LOG.md)). The work that
takes longer, the reading of a folder, its sort, and the reading of a
tag, calls Play itself every 20 ms, with a line in each of its loops:

```
IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
```

`PROCPUMP` only keeps the end of the track, which the main loop takes,
so that a new track never starts in the middle of other work. While a
track plays, BASIC reads no tag: the panel shows the track, not the
file under the cursor.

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
- **Other formats.** A tracker module (MOD) is cheap. Ogg Vorbis and AAC are larger decoders than MP3, and
  their cost would need measuring first. FLAC needs no multiplications
  to speak of, but more bytes from the card a second.
- **Playlists**, as `.m3u` files: read with `LINE INPUT#`, and saved
  with `PRINT#` from the order that is playing. They are BASIC alone,
  and may come in release 1.

## The plan

1. **Measure the decoder.** Done: minimp3 in fixed point, built for
   the host and for `niceemu`, within ISO 11172-4's full accuracy on
   its conformance streams, at about half of the processor's time for
   44.1 kHz stereo ([LOG.md](LOG.md), 2026-12-02). So 44.1 kHz stereo
   is in reach in C, and the fallbacks, a synthesis at 22.05 kHz or
   mono, are not needed.
2. **The core without the decoder.** Done in `niceemu`: every call of
   the table, for a WAV file, 8 or 16 bits, mono or stereo, through
   the sample player, under NiceMonMEGA65 V3.1's ROM. Playing 44.1 kHz
   stereo takes about 20 % of the processor, most of it in the
   monitor's reads of the card ([LOG.md](LOG.md)). Still to do: the
   same on the board.
3. **`MP3.BAS`**, the browser, the tags, and the panel, on the core of
   step 2. Done in `niceemu`, with the keys typed and the screens
   compared. It plays WAV files, and reads the tags and the formats of
   MP3 files, which play once the decoder is in the core.
4. **The decoder in the core**, with seek and the volume. Done in
   `niceemu`: the core plays the conformance streams to the sample of
   the host build, and seeks by a Xing table, by the frames, and by the
   bit rate. It takes 28M instructions a second of 44.1 kHz stereo at
   128 kbit/s, and 31M at 320 kbit/s ([LOG.md](LOG.md)).
5. **Release 1.** `MP3.BAS` says V1.0, `make dist` builds the
   archive, and `make board-test` checks the core on the board: each
   file of `tests/board/` must play in real time with no underrun.
   Done: `make board-test` passed on a MEGA65, the browser plays
   there, and the tag is `V1.0` ([LOG.md](LOG.md)).

## Building and testing

As in nice_chess: `make deps` fetches nice_cpu at the pinned tag,
`V4.0`, with its translator, runtime, and `niceemu`, NiceMonMEGA65 at
`V4.0.1`, which pins that tag, whose ROM it builds, and minimp3 at a pinned commit,
with the conformance streams of its `vectors/`, into `deps/`. They need
git, curl, Python 3, clang with the wasm32 target, a C compiler for the
host, and mtools and `mkfs.fat` for the card's image. `make core`
builds the core, `build/MP3CORE.BIN`. `make test` runs:

- the host build of the decoder on the 15 conformance streams of Layer
  III, MPEG-1 and MPEG-2, against their reference output, within
  ISO 11172-4's full accuracy: no sample more than 2 steps off, and an
  RMS error below 0.289 steps;
- the same with UBSan's checks of overflow, which stop at the first;
- the NICE build in `niceemu` on six of the streams, whose samples must
  be the host build's, by their hash;
- the core under the ROM in `niceemu`, on a card image with WAV files:
  BASIC loads it and calls each of its calls, and the screen must be
  as expected, and every sample that the sample player played, with
  `--pcm-wav`, the file's, at the volume set;
- the core again, on MP3 files made of six conformance streams: three
  played whole, whose samples must be the host build's, to the sample,
  and three after a seek, by a Xing table, by the frames that BASIC
  gives, and by the bit rate, whose samples must be the end of the
  host build's, from the frame where the seek lands. They play at
  `niceemu`'s `--step-rate 50000000`, the board's instructions a second
  at a CPI of 2, and no track may have an underrun;
- `MP3.BAS` under the ROM in `niceemu`, on a card image with folders,
  long names, tags of every version and encoding, Xing and VBRI
  headers, and MP3 and WAV files: each test of `tests/bas/` types its keys and
  compares the screen at the end, and one compares the samples played
  too. One plays a folder of MP3 files at `--step-rate 50000000`, with
  no underrun. CTRL-X halts the core, as `MP3.CFG` of the card has the line
  `TEST`, so that `niceemu` shows the screen.

`niceemu` gives the program all of its input at once, and BASIC keeps
31 keys typed ahead and drops those after them while the program is
busy. So `tests/bas/keys.py` puts 150 bytes of CTRL-A, which
`MP3.BAS` takes as no key, after each key of a test.

`make pure-test` tests `MP3PURE.BAS`, which `tools/mkbasic.py` makes of
`src/MP3.BAS` and `src/basic/`: the 15 streams, whose samples must be the
host build's with no underrun, the core's test of seeks, the tests of
`tests/bas/`, and its text, which BASIC must save as it is. It needs
NiceMonMEGA65 V4.2, which is not the pin, so `make test` leaves it out.
`PURE_NICEMON=DIR` names a checkout of it.

`make bench FILE=x.mp3` decodes a file in `niceemu` and prints the
instructions, per frame and per second of sound. Speed is measured in
`niceemu`'s instructions, which are the same on every run, and stated
as a share of the processor's time on the board, through the cycles
that nice_cpu's `bench/pipecycles.py` estimates.

On the MEGA65, with NiceMonMEGA65 V4.0.1 and `ETH=IP`, its Ethernet
port, or `PORT=/dev/ttyUSBn`, its debug UART:

- `make board-test` copies the core and six test files into
  `NICE/MP3TEST` of the board's card, with `nicemon.py sd`, and types
  `tests/board/board.bas` into BASIC, which plays each file and prints
  its underruns, the share of the processor in Play, and the cycles an
  instruction there, as the board counts them. Every file must play in
  about its length, with no underrun. Two of the files are pink noise
  that ffmpeg encodes with LAME, at 320 kbit/s and at a variable bit
  rate.
- `make board-install` copies `MP3.BAS` and `MP3CORE.BIN` into `NICE`.

`TCP=PORT` runs either on `niceemu --link PORT --sd0 IMG` instead, to
check the targets without a board; `niceemu` does not keep up there,
so the test has underruns.

## Open questions

1. Does the decoder fit in real time at 44.1 kHz stereo (step 1)?
   Yes, in C. On the board, the core, which reads the card and feeds
   the sample player too, takes 64 % of the processor at 128 kbit/s,
   and 73 % at 320 kbit/s, more than niceemu's instructions and the
   modelled CPI gave, 55 to 61 %: the reads of the card cost more cycles
   on the board ([LOG.md](LOG.md)).
2. Is BASIC's time between two calls of Play enough while it reads a
   large folder or a slow tag? The long work calls Play every 20 ms,
   and the redraw of the list takes about 13 ms ([LOG.md](LOG.md)), of
   the 25 ms or so that the core leaves a round. It is enough for a
   folder of five songs on the board; a large folder is not tried yet.
3. How long does `LOAD "MP3CORE.BIN"` take? 1.6 s on the board, for
   the core's 26K words ([LOG.md](LOG.md)). 13K of the words are its
   stack and its memory that starts as 0, which need not be loaded.
4. Where should the music live: anywhere under `NICE`, as above, or
   should the ROM's folder be widened for this program?
5. Is one screen, with the list and the panel together, better than a
   separate "now playing" screen?
