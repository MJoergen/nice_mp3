#!/usr/bin/env python3
"""Makes the files of the board's test into a folder, for
tools/nicemon.py sd put into NICE/MP3TEST of the board's card.

Usage: files.py DIR VECTORS

- SIN.MP3: l3-sin1k0db, 44.1 kHz, joint stereo, 128 kbit/s, 8 s.
- HE44.MP3: l3-he_44khz, 44.1 kHz, mono, VBR up to 320 kbit/s, 11 s.
- M2.MP3: M2L3_noise, MPEG-2, 22.05 kHz, stereo, 96 kbit/s, 10 s.
- N320.MP3: 20 s of pink noise, two channels apart, by LAME at
  320 kbit/s: the most work a frame of the decoder does.
- N128.MP3: the same noise by LAME at a variable bit rate (-q:a 2), with
  a Xing header and its table, for a seek.
- S16.WAV: 10 s of 16-bit stereo at 44.1 kHz, the most a WAV file reads.

The two of the noise need ffmpeg with libmp3lame.
"""

import os
import shutil
import struct
import subprocess
import sys

STREAMS = {"SIN.MP3": "l3-sin1k0db", "HE44.MP3": "l3-he_44khz", "M2.MP3": "M2L3_noise"}
NOISE = ("anoisesrc=d=20:c=pink:r=44100:a=0.3:seed=1[a];"
         "anoisesrc=d=20:c=pink:r=44100:a=0.3:seed=2[b];[a][b]amerge=inputs=2")


def wav(path: str, seconds: int) -> None:
    rate, n = 44100, 44100 * seconds
    data = b"".join(struct.pack("<hh", (i * 37) % 65536 - 32768, (i * 91) % 65536 - 32768)
                    for i in range(n))
    fmt = struct.pack("<HHIIHH", 1, 2, rate, rate * 4, 4, 16)
    body = b"WAVE" + b"fmt " + struct.pack("<I", 16) + fmt + b"data" + struct.pack("<I", len(data)) + data
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(body)) + body)


def lame(path: str, *args: str) -> None:
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-filter_complex", NOISE, "-c:a", "libmp3lame",
                    *args, "-map_metadata", "-1", path], check=True)


def main() -> int:
    out, vectors = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for name, stream in STREAMS.items():
        shutil.copyfile(os.path.join(vectors, stream + ".bit"), os.path.join(out, name))
    lame(os.path.join(out, "N320.MP3"), "-b:a", "320k")
    lame(os.path.join(out, "N128.MP3"), "-q:a", "2")
    wav(os.path.join(out, "S16.WAV"), 10)
    return 0


if __name__ == "__main__":
    sys.exit(main())
