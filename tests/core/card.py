#!/usr/bin/env python3
"""Makes the card of the core's test: a FAT32 image with the folder NICE.

Usage: card.py IMG CORE.BIN VECTORS

It writes these files into NICE with mtools' mcopy:
- MP3CORE.BIN: the core.
- S16.WAV: 16-bit stereo, 3 seconds, more than the FIFO of 4096
  samples and more than one read of the core, with a LIST chunk of an
  odd size, and its pad byte, before its fmt chunk.
- M8.WAV: 8-bit mono, 1 second.
- NOTWAV.WAV: text.
- FLOAT.WAV: format 3, floating point, which is no PCM.
Both are at 2000 Hz: niceemu with --step-time runs one step a
microsecond, and reads at that rate keep up with the sample player.
The samples are those of s16_samples() and m8_samples(), which check.py
compares with what the player played.

And the MP3 files of mp3.bas, from the conformance streams in VECTORS
(mp3_files below). The decoder does not keep up with them at one step a
microsecond, so they play with underruns, which check.py passes over.
Only the Python standard library, mkfs.fat, and mtools are used.
"""

import os
import struct
import subprocess
import sys
import tempfile

RATE = 2000
S16_FRAMES = RATE * 3
M8_FRAMES = RATE


def s16_samples() -> list[tuple[int, int]]:
    """The frames of S16.WAV: left and right, each distinct along the
    file, so that a sample dropped or repeated shows."""
    out = []
    x = 12345
    for i in range(S16_FRAMES):
        x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        out.append((((x >> 8) & 0xFFFF) - 0x8000 if i % 7 else i - 0x8000,
                    ((x >> 3) & 0xFFFF) - 0x8000))
    return out


def m8_samples() -> list[int]:
    """The bytes of M8.WAV."""
    return [(i * 37) & 0xFF for i in range(M8_FRAMES)]


def riff(*chunks: bytes) -> bytes:
    body = b"WAVE" + b"".join(chunks)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def chunk(name: bytes, data: bytes) -> bytes:
    pad = b"\0" if len(data) % 2 else b""
    return name + struct.pack("<I", len(data)) + data + pad


def fmt(tag: int, channels: int, rate: int, bits: int) -> bytes:
    align = channels * bits // 8
    return chunk(b"fmt ", struct.pack("<HHIIHH", tag, channels, rate,
                                      rate * align, align, bits))


def files(core: bytes) -> dict[str, bytes]:
    s16 = b"".join(struct.pack("<hh", l, r) for l, r in s16_samples())
    return {
        "MP3CORE.BIN": core,
        "S16.WAV": riff(chunk(b"LIST", b"INFOISFTnice"[:11]),
                        fmt(1, 2, RATE, 16), chunk(b"data", s16)),
        "M8.WAV": riff(fmt(1, 1, RATE, 8), chunk(b"data", bytes(m8_samples()))),
        "NOTWAV.WAV": b"This is no WAV file.\n",
        "FLOAT.WAV": riff(fmt(3, 1, RATE, 32), chunk(b"data", bytes(64))),
    }


# The MP3 files: the name on the card, and the conformance stream it is
# made from.
STREAMS = {
    "HE.MP3": "l3-hecommon",     # MPEG-1, 44.1 kHz, stereo, CRC
    "M2.MP3": "M2L3_compl24",    # MPEG-2, 24 kHz, mono
    "FREE.MP3": "l3-he_free",    # a free format, 44.1 kHz, stereo
    "CBR.MP3": "l3-compl",       # 64 kbit/s, 48 kHz, mono, after an ID3v2 tag
    "XING.MP3": "l3-test46",     # MPEG-2, 160 kbit/s, 22.05 kHz, stereo, after a Xing frame
    "VBR.MP3": "l3-test45",      # MPEG-2, VBR, 22.05 kHz, stereo, without a header
}


KBPS = {
    1: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
    2: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
}
RATES = {1: [44100, 48000, 32000], 2: [22050, 24000, 16000]}


def header(h: bytes) -> dict | None:
    """The fields of the header of a frame of MPEG-1 or MPEG-2 Layer III,
    of a bit rate that is not free, or None for bytes that are no such
    header."""
    if len(h) < 4 or h[0] != 0xFF or (h[1] & 0xF6) != 0xF2:
        return None
    mpeg = 1 if h[1] & 0x08 else 2
    bi, si = h[2] >> 4, (h[2] >> 2) & 3
    if bi in (0, 15) or si == 3:
        return None
    kbps, rate = KBPS[mpeg][bi], RATES[mpeg][si]
    spf = 1152 if mpeg == 1 else 576
    mono = h[3] >> 6 == 3
    return {
        "mpeg": mpeg, "rate": rate, "spf": spf, "kbps": kbps, "si": si,
        "size": spf // 8 * kbps * 1000 // rate + ((h[2] >> 1) & 1),
        "side": (17 if mono else 32) if mpeg == 1 else (9 if mono else 17),
    }


def frame_offsets(b: bytes) -> list[int]:
    """The start of each frame of a stream that starts with a frame, up
    to the first bytes that are no frame."""
    out, i = [], 0
    while (f := header(b[i:i + 4])) is not None:
        out.append(i)
        i += f["size"]
    return out


def xing(stream: bytes) -> bytes:
    """A frame of 64 kbit/s with a Xing header, of the frames, the bytes,
    and the table, before stream, a stream without CRC. The bytes and the
    table count from the start of this frame, as LAME's."""
    f = header(stream)
    bi = KBPS[f["mpeg"]].index(64)
    head = bytes([stream[0], stream[1], bi << 4 | f["si"] << 2, stream[3]])
    size = f["spf"] // 8 * 64000 // f["rate"]
    offs = frame_offsets(stream)
    total = size + len(stream)
    toc = bytes(min(255, (size + offs[i * len(offs) // 100]) * 256 // total) for i in range(100))
    body = head + bytes(f["side"]) + b"Xing" + struct.pack(">III", 7, len(offs), total) + toc
    return body + bytes(size - len(body)) + stream


def layer2() -> bytes:
    """Frames of MPEG-1 Layer II, 128 kbit/s, 44.1 kHz, of zeros."""
    return b"".join(bytes([0xFF, 0xFD, 0x80, 0x00]) + bytes(413) for _ in range(12))


def tag() -> bytes:
    """An ID3v2.3 tag with a title and 3000 bytes of padding."""
    body = b"TIT2" + struct.pack(">I", 5) + b"\0\0\0Tone" + bytes(3000)
    n = len(body)
    return b"ID3\3\0\0" + bytes([(n >> 21) & 127, (n >> 14) & 127, (n >> 7) & 127, n & 127]) + body


def stream(vectors: str, name: str) -> bytes:
    with open(os.path.join(vectors, name + ".bit"), "rb") as f:
        return f.read()


def mp3_files(vectors: str) -> dict[str, bytes]:
    out = {name: stream(vectors, s) for name, s in STREAMS.items()}
    out["CBR.MP3"] = tag() + out["CBR.MP3"]
    out["XING.MP3"] = xing(out["XING.MP3"])
    out["LAYER2.MP3"] = layer2()
    out["TEXT.MP3"] = b"This is no MP3 file.\n" * 100
    return out


def run(*cmd: str) -> None:
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def main() -> int:
    img, core_path, vectors = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(core_path, "rb") as f:
        core = f.read()
    with open(img, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    run("mkfs.fat", "-F", "32", "-s", "1", "-i", "4E494345", img)
    run("mmd", "-i", img, "::NICE")
    with tempfile.TemporaryDirectory() as tmp:
        for name, data in {**files(core), **mp3_files(vectors)}.items():
            path = os.path.join(tmp, name)
            with open(path, "wb") as f:
                f.write(data)
            run("mcopy", "-i", img, path, "::NICE/" + name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
