#!/usr/bin/env python3
"""Makes the card of MP3.BAS's tests: a FAT32 image with the folder NICE.

Usage: card.py IMG MP3CORE.BIN MP3.BAS

NICE has MP3.BAS, MP3CORE.BIN, and MP3.CFG, which starts in MUSIC with
the line TEST, so that CTRL-X halts the core. MUSIC has these:

- Jazz/01 So What.mp3: an ID3v2.3 tag in Latin-1, and MPEG-1 at
  128 kbit/s, 44.1 kHz, joint stereo, CBR, 100 frames.
- Jazz/02 Freddie Freeloader.mp3: an ID3v2.4 tag with a picture of
  100000 bytes before the title, a title in UTF-8 with an en dash, the
  artist in UTF-16 with its byte order mark, TDRC, and a Xing header of
  5000 frames: MPEG-1, 48 kHz, stereo, VBR.
- Jazz/03 Blue in Green.mp3: an ID3v1 tag alone, and a VBRI header of
  1000 frames: MPEG-2, 22.05 kHz, mono.
- Jazz/04 All Blues.mp3: no tag, and a second frame at another bit
  rate than the first, so its length is estimated.
- Jazz/06 A track ... cut.mp3: a name longer than the list's 66
  columns, and a path longer than BASIC's 80 characters, with an
  ID3v2.3 tag that BASIC cannot read, MPEG-1 at 320 kbit/s, 32 kHz,
  dual channel.
- Jazz/cover.jpg, which is no MP3 file, and Jazz/.hidden.
- Jazz/Bonus tracks/05 Flamenco Sketches.mp3, with an ID3v2.2 tag.
- Tones/A.wav: 16-bit stereo, 1 second; Tones/B.wav: 8-bit mono,
  1.5 seconds, both at 2000 Hz, which niceemu keeps up with; and
  Tones/notes.txt.
- Long/C.wav: 8-bit mono at 2000 Hz, 30 seconds, to seek in.
- Vast/01.wav to 30.wav, more names than the list has rows.
Only the Python standard library, mkfs.fat, and mtools are used.
"""

import os
import struct
import subprocess
import sys
import tempfile

BITRATES = {1: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
            2: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]}
RATES = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}
MODES = {"stereo": 0, "joint": 1, "dual": 2, "mono": 3}


def frame(ver: int, kbps: int, rate: int, mode: str, body: bytes = b"") -> bytes:
    """One Layer III frame without CRC: ver 3 MPEG-1, 2 MPEG-2, 0
    MPEG-2.5; the side information and the data are 0 but for body,
    which starts after the side information."""
    bi = BITRATES[1 if ver == 3 else 2].index(kbps)
    si = RATES[ver].index(rate)
    spf = 1152 if ver == 3 else 576
    size = spf // 8 * kbps * 1000 // rate
    mono = mode == "mono"
    side = (17 if mono else 32) if ver == 3 else (9 if mono else 17)
    head = bytes([0xFF, 0xE0 | ver << 3 | 1 << 1 | 1, bi << 4 | si << 2, MODES[mode] << 6])
    data = head + bytes(side) + body
    return data + bytes(size - len(data))


def syncsafe(n: int) -> bytes:
    return bytes([(n >> 21) & 127, (n >> 14) & 127, (n >> 7) & 127, n & 127])


def id3(version: int, frames: list[tuple[str, bytes]]) -> bytes:
    """An ID3v2 tag of version 2, 3, or 4 with these frames."""
    body = b""
    for fid, data in frames:
        if version == 2:
            body += fid.encode() + struct.pack(">I", len(data))[1:] + data
        elif version == 3:
            body += fid.encode() + struct.pack(">I", len(data)) + b"\0\0" + data
        else:
            body += fid.encode() + syncsafe(len(data)) + b"\0\0" + data
    body += bytes(64)  # padding
    return b"ID3" + bytes([version, 0, 0]) + syncsafe(len(body)) + body


def latin(s: str) -> bytes:
    return b"\0" + s.encode("latin-1")


def id3v1(title: str, artist: str, album: str, year: str) -> bytes:
    def f(s: str, n: int) -> bytes:
        return s.encode("latin-1").ljust(n, b"\0")
    return b"TAG" + f(title, 30) + f(artist, 30) + f(album, 30) + f(year, 4) + bytes(31)


def wav(rate: int, channels: int, bits: int, frames: int) -> bytes:
    n = frames * channels
    if bits == 16:
        data = b"".join(struct.pack("<h", (i * 997) % 20000 - 10000) for i in range(n))
    else:
        data = bytes((i * 37) & 0xFF for i in range(n))
    align = channels * bits // 8
    fmt = struct.pack("<HHIIHH", 1, channels, rate, rate * align, align, bits)
    body = b"WAVE" + b"fmt " + struct.pack("<I", 16) + fmt + b"data" + struct.pack("<I", len(data)) + data
    return b"RIFF" + struct.pack("<I", len(body)) + body


LONG = ("06 A track whose name is far too long to show in the list of the "
        "browser, so it is cut.mp3")


def files() -> dict[str, bytes]:
    so_what = id3(3, [("TIT2", latin("So What")), ("TPE1", latin("Miles Davis")),
                      ("TALB", latin("Kind of Blue")), ("TYER", latin("1959"))])
    so_what += b"".join(frame(3, 128, 44100, "joint") for _ in range(100))
    xing = b"Xing" + struct.pack(">II", 1, 5000)
    freddie = id3(4, [("APIC", b"\0image/jpeg\0\3\0" + bytes(100000)),
                      ("TIT2", b"\3" + "Freddie Freeloader – live".encode()),
                      ("TPE1", b"\1" + "Miles Davis".encode("utf-16")),
                      ("TDRC", latin("1959-03-02"))])
    freddie += frame(3, 320, 48000, "stereo", xing)
    freddie += b"".join(frame(3, 320, 48000, "stereo") for _ in range(20))
    vbri = frame(2, 64, 22050, "mono")
    vbri = vbri[:36] + b"VBRI" + struct.pack(">HHHII", 1, 0, 50, 100000, 1000) + vbri[54:]
    blue = vbri + b"".join(frame(2, 64, 22050, "mono") for _ in range(30))
    blue += id3v1("Blue in Green", "Miles Davis", "Kind of Blue", "1959")
    all_blues = frame(3, 128, 44100, "stereo") + frame(3, 192, 44100, "stereo") * 40
    long_ = id3(3, [("TIT2", latin("A long one")), ("TPE1", latin("Nobody"))])
    long_ += b"".join(frame(3, 320, 32000, "dual") for _ in range(50))
    flamenco = id3(2, [("TT2", latin("Flamenco Sketches")), ("TP1", latin("Miles Davis")),
                       ("TAL", latin("Kind of Blue")), ("TYE", latin("1959"))])
    flamenco += b"".join(frame(3, 160, 44100, "joint") for _ in range(60))
    vast = {f"MUSIC/Vast/{i:02}.wav": wav(2000, 1, 8, 100 * i) for i in range(1, 31)}
    return vast | {
        "MUSIC/Jazz/01 So What.mp3": so_what,
        "MUSIC/Jazz/02 Freddie Freeloader.mp3": freddie,
        "MUSIC/Jazz/03 Blue in Green.mp3": blue,
        "MUSIC/Jazz/04 All Blues.mp3": all_blues,
        "MUSIC/Jazz/" + LONG: long_,
        "MUSIC/Jazz/cover.jpg": bytes(90234),
        "MUSIC/Jazz/.hidden": b"x",
        "MUSIC/Jazz/Bonus tracks/05 Flamenco Sketches.mp3": flamenco,
        "MUSIC/Tones/A.wav": wav(2000, 2, 16, 2000),
        "MUSIC/Tones/B.wav": wav(2000, 1, 8, 3000),
        "MUSIC/Tones/notes.txt": b"Two tones at 2000 Hz.\n",
        "MUSIC/Long/C.wav": wav(2000, 1, 8, 60000),
        "MP3.CFG": b"MUSIC\n15\n0\n0\nTEST\n",
    }


def run(*cmd: str) -> None:
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def main() -> int:
    img, core, bas = sys.argv[1:4]
    with open(img, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    run("mkfs.fat", "-F", "32", "-s", "1", "-i", "4E494345", img)
    run("mmd", "-i", img, "::NICE", "::NICE/MUSIC", "::NICE/MUSIC/Jazz",
        "::NICE/MUSIC/Jazz/Bonus tracks", "::NICE/MUSIC/Tones",
        "::NICE/MUSIC/Long", "::NICE/MUSIC/Vast")
    run("mcopy", "-i", img, core, "::NICE/MP3CORE.BIN")
    run("mcopy", "-i", img, bas, "::NICE/MP3.BAS")
    with tempfile.TemporaryDirectory() as tmp:
        for i, (name, data) in enumerate(sorted(files().items())):
            path = os.path.join(tmp, str(i))
            with open(path, "wb") as f:
                f.write(data)
            run("mcopy", "-i", img, path, "::NICE/" + name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
