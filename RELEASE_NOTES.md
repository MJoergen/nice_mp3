# Release notes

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
