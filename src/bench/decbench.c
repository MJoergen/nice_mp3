/* decbench.c: decodes an MP3 file from the console and counts the
 * instructions of each frame, on NICE; on the host, it decodes only.
 *
 * The file comes byte by byte from stdin (niceemu --input FILE), through
 * a buffer of 16 KB, as the core will read it from the card. The output
 * is the format of the stream, a hash of the samples (FNV-1a over their
 * bytes, little-endian), and on NICE the instructions: in all, per
 * frame, the most of a frame, and per second of sound. The host build
 * prints the same lines with the instructions 0, so that a test compares
 * the hashes of the two builds.
 *
 * With -D DUMP, it writes the samples to stdout instead, as raw 16-bit
 * little-endian, and nothing else.
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "mp3dec.h"

#ifdef __wasm__
#include <nice.h>
#define read_byte() nice_getc()
#else
static unsigned long long nice_instructions(void) { return 0; }
#define read_byte() getchar()
#endif

#define BUF_BYTES 16384
#define REFILL_BELOW 8192

static uint8_t buf[BUF_BYTES];
static int buf_len, buf_pos, at_eof;
static mp3d_t dec;
static int16_t pcm[MP3D_MAX_SAMPLES_PER_FRAME];

/* Moves the unread bytes to the start and fills the buffer up. */
static void refill(void)
{
    memmove(buf, buf + buf_pos, buf_len - buf_pos);
    buf_len -= buf_pos;
    buf_pos = 0;
    while (!at_eof && buf_len < BUF_BYTES) {
        int c = read_byte();
        if (c < 0) {
            at_eof = 1;
            break;
        }
        buf[buf_len++] = (uint8_t)c;
    }
}

/* Skips n bytes of the input. */
static void skip(long n)
{
    while (n > 0) {
        long here = buf_len - buf_pos;
        if (here > n)
            here = n;
        buf_pos += (int)here;
        n -= here;
        if (n > 0) {
            refill();
            if (buf_len == 0)
                return;
        }
    }
}

int main(void)
{
    uint32_t hash = 2166136261u;
    unsigned long long total = 0, most = 0;
    unsigned long frames = 0, samples = 0, skipped = 0;
    int hz = 0, channels = 0, i;
    mp3d_info_t info;

    refill();
    skip(mp3d_id3v2_size(buf, buf_len));
    mp3d_init(&dec);
    for (;;) {
        unsigned long long t0, t;
        int n;
        if (buf_len - buf_pos < REFILL_BELOW)
            refill();
        if (buf_pos >= buf_len)
            break;
        t0 = nice_instructions();
        n = mp3d_decode_frame(&dec, buf + buf_pos, buf_len - buf_pos, pcm, &info);
        t = nice_instructions() - t0;
        if (!info.frame_bytes)
            break;
        buf_pos += info.frame_bytes;
        if (!n) {
            skipped++;
            continue;
        }
        frames++;
        total += t;
        if (t > most)
            most = t;
        samples += n;
        hz = info.hz;
        channels = info.channels;
#ifdef DUMP
        fwrite(pcm, sizeof(int16_t), (size_t)n * info.channels, stdout);
#endif
        for (i = 0; i < n * info.channels; i++) {
            uint16_t s = (uint16_t)pcm[i];
            hash = (hash ^ (s & 0xff)) * 16777619u;
            hash = (hash ^ (s >> 8)) * 16777619u;
        }
    }
#ifndef DUMP
    printf("frames %lu, skipped %lu, %d Hz, %d channels, %lu samples\n",
           frames, skipped, hz, channels, samples);
    printf("hash %08lx\n", (unsigned long)hash);
    printf("instructions %llu, per frame %llu, most %llu\n",
           total, frames ? total / frames : 0, most);
    /* Per second of sound: total * hz / samples. */
    printf("per second %llu\n", samples ? total * hz / samples : 0);
#endif
    return 0;
}
