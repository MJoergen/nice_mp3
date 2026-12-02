#!/usr/bin/env python3
"""Checks the samples that the sample player played in the test of the
core, the file of niceemu's --pcm-wav, against those of the files.

Usage: check.py PLAYED.WAV
       check.py PLAYED.WAV DECODE VECTORS

play.bas plays, in this order: S16.WAV whole, M8.WAV at volume 7,
S16.WAV from second 2, and M8.WAV whole with a pause. The samples that
are 0 on both channels are left out on both sides, as an underrun, the
time between two tracks, and a pause may add them; then the two must be
the same, sample for sample.

With DECODE, the host build of tools/decode.c, it checks the run of
mp3.bas instead, against what DECODE makes of the streams of the card:
HE.MP3, M2.MP3, and FREE.MP3 at volume 7, whole, and to the sample;
then CBR.MP3, XING.MP3, and VBR.MP3 from a seek (SEEKS). The decoder
starts at the frame of the seek with its state and its bit reservoir
empty, so the first frames that it plays after a seek differ. Their
samples are passed over, and the rest must be the end of the stream,
from the frame where the core's arithmetic lands, or a few after.
"""

import os
import struct
import subprocess
import sys
import tempfile

import card

# The frames after a seek that the decoder may not play, or play
# otherwise than from the start: those whose bit reservoir starts before
# the seek, up to 511 bytes, which are 3 frames of 64 kbit/s at 48 kHz,
# and the first that it plays, whose state starts empty.
SLACK = 4

# The seeks of mp3.bas: the file, the second, and the frames that BASIC
# gives.
SEEKS = (("CBR.MP3", 3, 0), ("XING.MP3", 1, 0), ("VBR.MP3", 18, 822))


def played(path: str) -> tuple[int, list[tuple[int, int]]]:
    """The rate and the frames of a WAV file of 16-bit stereo."""
    with open(path, "rb") as f:
        b = f.read()
    rate = struct.unpack_from("<I", b, 24)[0]
    i = 12
    while b[i:i + 4] != b"data":
        i += 8 + struct.unpack_from("<I", b, i + 4)[0]
    n = struct.unpack_from("<I", b, i + 4)[0]
    data = b[i + 8:i + 8 + n]
    return rate, [struct.unpack_from("<hh", data, j) for j in range(0, len(data) - 3, 4)]


def scaled(v: int, gain: int) -> int:
    return (v * gain) >> 15


def expected() -> list[tuple[int, int]]:
    s16 = card.s16_samples()
    m8 = [(v - 128) * 256 for v in card.m8_samples()]
    out = list(s16)
    out += [(scaled(v, 2195), scaled(v, 2195)) for v in m8]
    out += s16[2 * card.RATE:]
    out += [(v, v) for v in m8]
    return out


def decoded(decode: str, data: bytes) -> list[tuple[int, int]]:
    """The frames that the host decoder makes of an MP3 file, both
    channels of a mono file the same."""
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = os.path.join(tmp, "in.mp3"), os.path.join(tmp, "out.pcm")
        with open(src, "wb") as f:
            f.write(data)
        subprocess.run([decode, src, dst], check=True, stdout=subprocess.DEVNULL)
        with open(dst, "rb") as f:
            raw = f.read()
    v = struct.unpack(f"<{len(raw) // 2}h", raw)
    i = 0
    while data[i] != 0xFF or data[i + 1] & 0xE0 != 0xE0:
        i += 1
    if data[i + 3] >> 6 == 3:
        return [(x, x) for x in v]
    return [(v[j], v[j + 1]) for j in range(0, len(v), 2)]


def nonzero(frames: list[tuple[int, int]]) -> tuple[list[tuple[int, int]], list[int]]:
    """The frames that are not 0, and the index of each in frames."""
    idx = [i for i, f in enumerate(frames) if f != (0, 0)]
    return [frames[i] for i in idx], idx


def seek_frame(data: bytes, second: int, frames: int) -> tuple[int, int, int]:
    """The frame that the core's Seek lands on, as it finds the position
    (core.c, mp3_position): its index in the frames that the host
    decoder decodes, the samples of a frame, and the sample of second."""
    tag = 0
    if data[:3] == b"ID3":
        tag = 10 + ((data[6] << 21) | (data[7] << 14) | (data[8] << 7) | data[9])
    offs = card.frame_offsets(data[tag:])
    f = card.header(data[tag:])
    rate, spf = f["rate"], f["spf"]
    frame = second * rate // spf
    x = f["side"] + 4
    if data[tag + x:tag + x + 4] == b"Xing":
        n, total = struct.unpack_from(">II", data, tag + x + 8)
        toc = data[tag + x + 16:tag + x + 116]
        q = frame * 25600 // n
        a, b = toc[q >> 8], toc[(q >> 8) + 1] if (q >> 8) < 99 else 256
        at = (a * 256 + (b - a) * (q & 255)) * total // 65536
    elif frames:
        at = (len(data) - tag) * frame // frames
    else:
        at = frame * spf * f["kbps"] * 125 // rate
    first = next(i for i, o in enumerate(offs) if o >= at)
    return first, spf, second * rate


def check_mp3(got: list[tuple[int, int]], decode: str, vectors: str) -> int:
    files = card.mp3_files(vectors)
    g, _ = nonzero(got)
    pos = 0
    for name, gain in (("HE.MP3", 32768), ("M2.MP3", 32768), ("FREE.MP3", 2195)):
        want, _ = nonzero([(scaled(a, gain), scaled(b, gain)) for a, b in decoded(decode, files[name])])
        if g[pos:pos + len(want)] != want:
            n = next((i for i, (a, b) in enumerate(zip(g[pos:], want)) if a != b), len(want))
            print(f"FAIL core MP3 samples: {name}, sample {n} of {len(want)}")
            return 1
        pos += len(want)
    for name, second, frames in SEEKS:
        want, idx = nonzero(decoded(decode, files[name]))
        first, spf, target = seek_frame(files[name], second, frames)
        # The frames that may differ are passed over; the next 64
        # samples must be the stream's, a frame from where the seek
        # landed, and the rest of the track all of the stream's end.
        skip = pos + SLACK * spf
        probe = g[skip:skip + 64]
        hits = [i for i in range(len(want) - 64) if want[i:i + 64] == probe]
        p = min(hits, key=lambda i: abs(idx[i] - (first + SLACK) * spf), default=None)
        if p is None:
            print(f"FAIL core MP3 samples: {name}, the samples after the seek are not the stream's")
            return 1
        start = idx[p] - SLACK * spf
        if not first * spf <= start <= (first + SLACK) * spf:
            print(f"FAIL core MP3 samples: {name} from sample {start}, not from frame {first}, "
                  f"sample {first * spf}")
            return 1
        if g[skip:skip + len(want) - p] != want[p:]:
            print(f"FAIL core MP3 samples: {name} differs after the seek")
            return 1
        pos = skip + len(want) - p
    if pos != len(g):
        print(f"FAIL core MP3 samples: {len(g) - pos} samples after the end")
        return 1
    print(f"PASS core MP3 samples: {len(g)} samples, and {len(got) - len(g)} of silence")
    return 0


def main() -> int:
    rate, got = played(sys.argv[1])
    if len(sys.argv) > 2:
        return check_mp3(got, sys.argv[2], sys.argv[3])
    want = expected()
    if rate != card.RATE:
        print(f"FAIL core samples: the rate is {rate}, not {card.RATE}")
        return 1
    g = [f for f in got if f != (0, 0)]
    w = [f for f in want if f != (0, 0)]
    for i, (a, b) in enumerate(zip(g, w)):
        if a != b:
            print(f"FAIL core samples: sample {i} is {a}, not {b}")
            return 1
    if len(g) != len(w):
        print(f"FAIL core samples: {len(g)} samples, not {len(w)}")
        return 1
    print(f"PASS core samples: {len(w)} samples, and {len(got) - len(g)} of silence")
    return 0


if __name__ == "__main__":
    sys.exit(main())
