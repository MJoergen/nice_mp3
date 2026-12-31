/* frames.c: decodes an MP3 file with src/decoder, on the host, to a word a
 * sample as the player takes it, the left value and then the right one,
 * and a mono sample in both. So a stream that changes from mono to stereo
 * compares with what mp3dec.bas plays.
 *
 * Usage: frames in.mp3 out.pcm
 */
#include <stdio.h>
#include <stdlib.h>

#include "mp3dec.h"

int main(int argc, char **argv)
{
    static unsigned char buf[1 << 24];
    static mp3d_t dec;
    static int16_t pcm[MP3D_MAX_SAMPLES_PER_FRAME];
    mp3d_info_t info;
    FILE *in = argc == 3 ? fopen(argv[1], "rb") : NULL;
    FILE *out = in ? fopen(argv[2], "wb") : NULL;
    long n, pos;

    if (!out) {
        fprintf(stderr, "usage: frames in.mp3 out.pcm\n");
        return 2;
    }
    n = (long)fread(buf, 1, sizeof(buf), in);
    pos = mp3d_id3v2_size(buf, (int)n);
    mp3d_init(&dec);
    while (pos < n) {
        int i, samples = mp3d_decode_frame(&dec, buf + pos, (int)(n - pos), pcm, &info);
        if (!info.frame_bytes)
            break;
        pos += info.frame_bytes;
        for (i = 0; i < samples; i++) {
            int16_t lr[2];
            lr[0] = pcm[i * info.channels];
            lr[1] = pcm[i * info.channels + info.channels - 1];
            fwrite(lr, sizeof(lr[0]), 2, out);
        }
    }
    fclose(out);
    fclose(in);
    return 0;
}
