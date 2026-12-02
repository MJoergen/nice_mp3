#!/usr/bin/env python3
"""Makes the card of the core's test: a FAT32 image with the folder NICE.

Usage: card.py IMG CORE.BIN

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
compares with what the player played. Only the Python
standard library, mkfs.fat, and mtools are used.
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


def run(*cmd: str) -> None:
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def main() -> int:
    img, core_path = sys.argv[1], sys.argv[2]
    with open(core_path, "rb") as f:
        core = f.read()
    with open(img, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    run("mkfs.fat", "-F", "32", "-s", "1", "-i", "4E494345", img)
    run("mmd", "-i", img, "::NICE")
    with tempfile.TemporaryDirectory() as tmp:
        for name, data in files(core).items():
            path = os.path.join(tmp, name)
            with open(path, "wb") as f:
                f.write(data)
            run("mcopy", "-i", img, path, "::NICE/" + name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
