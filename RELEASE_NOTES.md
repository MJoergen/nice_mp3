# Release notes

## V2.0

For NiceMonMEGA65 V4.0 and later, which run a program from `0x40000`,
where V3.5 and before ran it from `0x8000`. Copy both files, `MP3.BAS`
and `MP3CORE.BIN`, into the folder `NICE` of the card again: the files
of V1.1 do not run under V4.0, and those of V2.0 not under V3.5 or
before. V1.1 stays for those.

- The core is at `0x4E000`, where it was at `0x16000`, and `MP3.BAS`
  sets `HIMEM` there. It ends below `0x5C800`, BASIC's `HIMEM` on the
  MEGA65 from V4.0.1, so it leaves the TLS area of HTTPS alone.
- On NiceMonMEGA65 V3.5 and older, `MP3.BAS` says that it needs V4.0,
  and ends. On a board without the sample player, the Nexys4DDR, it
  says that it needs a MEGA65 before it loads the core.
- Built with nice_cpu V4.0 and NiceMonMEGA65 V4.0.1. The decoder gives
  the same samples, in the same instructions. The core has 25,908
  words, where 28,277, by nice_cpu's quick instructions, and `LOAD`
  reads it in 1.6 s, where 1.7.

The known limits are those of V1.0.

## V1.1

For NiceMonMEGA65 V3.2 and later, whose screen has 32 rows. Copy both
files, `MP3.BAS` and `MP3CORE.BIN`, into the folder `NICE` of the card
again.

- The list has 22 rows, where it had 18, and the panel and the keys are
  at the bottom of the 32 rows.
- On NiceMonMEGA65 V3.1 and older, `MP3.BAS` says that it needs V3.2,
  and ends. V1.0 stays for those.
- The page of help says what the marks `>` and `*` are.
- Built with nice_cpu and NiceMonMEGA65 V3.3. The decoder gives the same
  samples, in the same instructions. The core has 28,277 words, where
  28,057.
- The tests play MP3 files in `niceemu` at about the speed of the
  board, and fail on an underrun.

The known limits are those of V1.0.

## V1.0

The first release: an MP3 player for the MEGA65 with NiceMonMEGA65
V3.1, a browser in BASIC, `MP3.BAS`, and a decoder and player in
machine code, `MP3CORE.BIN`. Copy both into the folder `NICE` of the
card, and type `RUN "MP3"` at `READY.` (README.md, "Installing").

- Plays MP3 files: MPEG-1, MPEG-2, and MPEG-2.5 Layer III, mono and
  stereo, at a constant or a variable bit rate, up to 320 kbit/s at
  48 kHz. The decoder is minimp3 in fixed point.
- Plays WAV files of PCM of 8 or 16 bits, mono or stereo.
- Browses the folders of the card under `NICE`, with the title, the
  artist, the album, and the year from ID3v2.2 to 2.4 and ID3v1 tags,
  the format, and the length.
- Plays on through a folder, with pause, stop, seek by 10 and 60
  seconds, next and previous, the volume in 16 steps of 3 dB, repeat of
  the folder or the track, and shuffle.
- Keeps the folder, the volume, repeat, and shuffle in `NICE/MP3.CFG`.

Known limits:

- BASIC opens paths of up to 80 characters: a file whose path is longer
  plays, without its tag, and a folder whose path is longer is not
  listed.
- A seek in a file of a variable bit rate without a Xing or VBRI header
  lands only about the second.
- The core is 28K words, which `LOAD` reads in 1.7 s at the start.
- At 44.1 kHz stereo the core takes 64 % of the processor at
  128 kbit/s, and 73 % at 320 kbit/s, measured on the board; BASIC has
  the rest.
