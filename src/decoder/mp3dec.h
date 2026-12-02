/* mp3dec.h: a fixed-point decoder of MPEG-1, MPEG-2, and MPEG-2.5
 * Layer III, for NICE and the host.
 *
 * It is minimp3 (https://github.com/lieff/minimp3, CC0) with its Layer
 * III path turned into integer arithmetic: the samples are Q23, and each
 * product is the high word of a 32 by 32 bit product, which the NICE
 * translator turns into a read of the math unit's SMUL_HI. There is no
 * floating point, no malloc, and no I/O, so the same file builds for
 * NICE and for the host, with the same output to the bit.
 */
#ifndef MP3DEC_H
#define MP3DEC_H

#include <stdint.h>

#define MP3D_MAX_SAMPLES_PER_FRAME (1152 * 2)

typedef struct {
    int frame_bytes;   /* the bytes used, from the start of the buffer */
    int frame_offset;  /* where the frame starts in the buffer */
    int channels;      /* 1 or 2 */
    int hz;            /* the sample rate */
    int layer;         /* 1, 2, or 3; only 3 is decoded */
    int bitrate_kbps;  /* 0 for free format */
} mp3d_info_t;

/* The state of a stream, kept from one frame to the next. */
typedef struct {
    int32_t mdct_overlap[2][9 * 32];
    int32_t qmf_state[15 * 2 * 32];
    int reserv, free_format_bytes;
    uint8_t header[4], reserv_buf[511];
} mp3d_t;

void mp3d_init(mp3d_t *dec);

/* Decodes the first frame in the mp3_bytes bytes at mp3 into pcm, which
 * holds MP3D_MAX_SAMPLES_PER_FRAME samples, interleaved for stereo.
 * Returns the samples per channel, or 0 when there is no frame, the
 * frame is not Layer III, or the bit reservoir is still filling. In all
 * cases info->frame_bytes is the number of bytes to skip; 0 means that
 * no frame was found in the buffer. With pcm NULL, it only reads the
 * header. */
int mp3d_decode_frame(mp3d_t *dec, const uint8_t *mp3, int mp3_bytes,
                      int16_t *pcm, mp3d_info_t *info);

/* The size of an ID3v2 tag at buf, its header and footer included, or
 * 0 when buf does not start with one. */
int mp3d_id3v2_size(const uint8_t *buf, int bytes);

#endif
