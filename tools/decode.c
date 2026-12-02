/* decode.c: decodes an MP3 file to raw 16-bit samples, on the host.
 *
 * Built with -DREF, it decodes with minimp3 (deps/minimp3, its C code,
 * no SIMD); else with src/decoder. The output is the samples as they
 * come, interleaved for stereo, little-endian, as the .pcm files of the
 * conformance vectors are.
 *
 * Usage: decode in.mp3 out.pcm
 */
#include <stdio.h>
#include <stdlib.h>

#ifdef REF
#define MINIMP3_IMPLEMENTATION
#define MINIMP3_NO_SIMD
#include "minimp3.h"
typedef mp3dec_t dec_t;
typedef mp3dec_frame_info_t info_t;
#define dec_init mp3dec_init
#define dec_frame mp3dec_decode_frame
#define MAX_SAMPLES MINIMP3_MAX_SAMPLES_PER_FRAME
#else
#include <assert.h>
#include "mp3dec.h"
typedef mp3d_t dec_t;
typedef mp3d_info_t info_t;
#define dec_init mp3d_init
#define dec_frame mp3d_decode_frame
#define MAX_SAMPLES MP3D_MAX_SAMPLES_PER_FRAME
#endif

int main(int argc, char **argv)
{
    FILE *in, *out;
    long n, pos = 0;
    unsigned char *buf;
    static dec_t dec;
    static short pcm[MAX_SAMPLES];
    info_t info;

    if (argc != 3) {
        fprintf(stderr, "usage: %s in.mp3 out.pcm\n", argv[0]);
        return 2;
    }
    in = fopen(argv[1], "rb");
    if (!in) {
        perror(argv[1]);
        return 1;
    }
    fseek(in, 0, SEEK_END);
    n = ftell(in);
    fseek(in, 0, SEEK_SET);
    buf = malloc(n ? n : 1);
    if (!buf || fread(buf, 1, n, in) != (size_t)n) {
        fprintf(stderr, "%s: cannot read\n", argv[1]);
        return 1;
    }
    fclose(in);
    out = fopen(argv[2], "wb");
    if (!out) {
        perror(argv[2]);
        return 1;
    }
    dec_init(&dec);
    while (pos < n) {
        int samples = dec_frame(&dec, buf + pos, (int)(n - pos), pcm, &info);
        if (!info.frame_bytes)
            break;
        pos += info.frame_bytes;
        if (samples)
            fwrite(pcm, sizeof(short), (size_t)samples * info.channels, out);
    }
    fclose(out);
    free(buf);
    return 0;
}
