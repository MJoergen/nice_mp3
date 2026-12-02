/* mp3dec.c: a fixed-point decoder of MPEG Layer III. See mp3dec.h.
 *
 * The structure, the tables, and the fast transforms are minimp3's
 * (https://github.com/lieff/minimp3, commit 48e3a085, CC0), function by
 * function, so that each can be compared with its original. What is new
 * is the arithmetic:
 *
 * - A sample is an int32_t with FRAC fraction bits, 26: minimp3's float
 *   times 2^26. Full scale is about 0.5 there, so 2^25, and one step of
 *   the 16-bit output is 1024. The largest value of the conformance
 *   streams, 3.9 in l3-si_huff, leaves the transforms a factor 8 before
 *   they overflow (LOG.md, 2026-12-02).
 * - A product with a constant c is mulh(x, C), the high word of the
 *   64-bit product, with C = c * 2^(32-k), scaled up by 2^k after. Most
 *   constants are below 1, in Q31, with k = 1: MUL31.
 * - Dequantization is x^(4/3) from a table, times a scale factor of
 *   2^(e/4), which is a mantissa of 2^((e&3)/4) and a shift by e>>2.
 * - The synthesis window is minimp3's integer window times 2^14, so that
 *   its sums are the output samples with FRAC - 18 fraction bits.
 */
#include "mp3dec.h"

#include <string.h>

#include "mp3tab.h"

/* The fraction bits of a sample: minimp3's float times 2^FRAC. */
#ifndef FRAC
#define FRAC 26
#endif

#define MAX_FREE_FORMAT_FRAME_SIZE 2304
#define MAX_FRAME_SYNC_MATCHES     10
#define MAX_L3_FRAME_PAYLOAD_BYTES MAX_FREE_FORMAT_FRAME_SIZE
#define MAX_BITRESERVOIR_BYTES     511
#define SHORT_BLOCK_TYPE           2
#define STOP_BLOCK_TYPE            3
#define MODE_MONO                  3
#define MODE_JOINT_STEREO          1
#define HDR_SIZE                   4
#define HDR_IS_MONO(h)             (((h[3]) & 0xC0) == 0xC0)
#define HDR_IS_MS_STEREO(h)        (((h[3]) & 0xE0) == 0x60)
#define HDR_IS_FREE_FORMAT(h)      (((h[2]) & 0xF0) == 0)
#define HDR_IS_CRC(h)              (!((h[1]) & 1))
#define HDR_TEST_PADDING(h)        ((h[2]) & 0x2)
#define HDR_TEST_MPEG1(h)          ((h[1]) & 0x8)
#define HDR_TEST_NOT_MPEG25(h)     ((h[1]) & 0x10)
#define HDR_TEST_I_STEREO(h)       ((h[3]) & 0x10)
#define HDR_TEST_MS_STEREO(h)      ((h[3]) & 0x20)
#define HDR_GET_STEREO_MODE(h)     (((h[3]) >> 6) & 3)
#define HDR_GET_STEREO_MODE_EXT(h) (((h[3]) >> 4) & 3)
#define HDR_GET_LAYER(h)           (((h[1]) >> 1) & 3)
#define HDR_GET_BITRATE(h)         ((h[2]) >> 4)
#define HDR_GET_SAMPLE_RATE(h)     (((h[2]) >> 2) & 3)
#define HDR_GET_MY_SAMPLE_RATE(h)  (HDR_GET_SAMPLE_RATE(h) + (((h[1] >> 3) & 1) + ((h[1] >> 4) & 1)) * 3)
#define HDR_IS_FRAME_576(h)        ((h[1] & 14) == 2)
#define HDR_IS_LAYER_1(h)          ((h[1] & 6) == 6)

#define MINIMP3_MIN(a, b) ((a) > (b) ? (b) : (a))
#define MINIMP3_MAX(a, b) ((a) < (b) ? (b) : (a))

/* ---- Fixed point ---------------------------------------------------- */

/* The high word of the signed product: one read of SMUL_HI on NICE. */
static inline int32_t mulh(int32_t a, int32_t b)
{
    return (int32_t)(((int64_t)a * b) >> 32);
}

/* c * 2^(32-k), rounded, for a constant c with |c| < 2^(k-1). A c of 1 in
 * Q31 becomes the largest Q31 value. */
#define QK(c, k) ((int32_t)((c) * (double)(1LL << (32 - (k))) >= 2147483647.0 ? 2147483647 \
                  : (c) * (double)(1LL << (32 - (k))) + ((c) < 0 ? -0.5 : 0.5)))
#define Q31(c) QK(c, 1)

/* x * c, with C = Q31(c): the product loses the lowest bit. */
#define MUL31(x, C) (mulh((x), (C)) * 2)
/* x * c, with C = QK(c, k). */
#define MULK(x, C, k) (mulh((x), (C)) * (1 << (k)))

/* ---- Bits ----------------------------------------------------------- */

typedef struct {
    const uint8_t *buf;
    int pos, limit;
} bs_t;

typedef struct {
    const uint8_t *sfbtab;
    uint16_t part_23_length, big_values, scalefac_compress;
    uint8_t global_gain, block_type, mixed_block_flag, n_long_sfb, n_short_sfb;
    uint8_t table_select[3], region_count[3], subblock_gain[3];
    uint8_t preflag, scalefac_scale, count1_table, scfsi;
} L3_gr_info_t;

/* The scale of a band: a value x^(4/3) in Q25 times m, shifted right by
 * sh, and then left by up, is the sample. A value x^(4/3) in Q13 is
 * shifted by shb instead of sh: right when positive, left when negative.
 * up is 0 but in a band of a scale above 2^-2, which L3_scale_up
 * shifts after the Huffman decoding. */
typedef struct {
    int32_t m;
    int32_t sh;
    int32_t shb;
    int32_t up;
} band_scale_t;

typedef struct {
    bs_t bs;
    uint8_t maindata[MAX_BITRESERVOIR_BYTES + MAX_L3_FRAME_PAYLOAD_BYTES + 8];
    L3_gr_info_t gr_info[4];
    int32_t grbuf[2][576], syn[18 + 15][2 * 32];
    band_scale_t scf[40];
    uint8_t ist_pos[2][39];
} mp3d_scratch_t;

/* The work space of a frame: too large for the wasm stack. */
static mp3d_scratch_t g_scratch;

static void bs_init(bs_t *bs, const uint8_t *data, int bytes)
{
    bs->buf = data;
    bs->pos = 0;
    bs->limit = bytes * 8;
}

static uint32_t get_bits(bs_t *bs, int n)
{
    uint32_t next, cache = 0, s = bs->pos & 7;
    int shl = n + s;
    const uint8_t *p = bs->buf + (bs->pos >> 3);
    if ((bs->pos += n) > bs->limit)
        return 0;
    next = *p++ & (255 >> s);
    while ((shl -= 8) > 0) {
        cache |= next << shl;
        next = *p++;
    }
    return cache | (next >> -shl);
}

/* ---- Headers -------------------------------------------------------- */

static int hdr_valid(const uint8_t *h)
{
    return h[0] == 0xff &&
           ((h[1] & 0xF0) == 0xf0 || (h[1] & 0xFE) == 0xe2) &&
           (HDR_GET_LAYER(h) != 0) &&
           (HDR_GET_BITRATE(h) != 15) &&
           (HDR_GET_SAMPLE_RATE(h) != 3);
}

static int hdr_compare(const uint8_t *h1, const uint8_t *h2)
{
    return hdr_valid(h2) &&
           ((h1[1] ^ h2[1]) & 0xFE) == 0 &&
           ((h1[2] ^ h2[2]) & 0x0C) == 0 &&
           !(HDR_IS_FREE_FORMAT(h1) ^ HDR_IS_FREE_FORMAT(h2));
}

static unsigned hdr_bitrate_kbps(const uint8_t *h)
{
    static const uint8_t halfrate[2][3][15] = {
        { { 0,4,8,12,16,20,24,28,32,40,48,56,64,72,80 }, { 0,4,8,12,16,20,24,28,32,40,48,56,64,72,80 }, { 0,16,24,28,32,40,48,56,64,72,80,88,96,112,128 } },
        { { 0,16,20,24,28,32,40,48,56,64,80,96,112,128,160 }, { 0,16,24,28,32,40,48,56,64,80,96,112,128,160,192 }, { 0,16,32,48,64,80,96,112,128,144,160,176,192,208,224 } },
    };
    return 2 * halfrate[!!HDR_TEST_MPEG1(h)][HDR_GET_LAYER(h) - 1][HDR_GET_BITRATE(h)];
}

static unsigned hdr_sample_rate_hz(const uint8_t *h)
{
    static const unsigned g_hz[3] = { 44100, 48000, 32000 };
    return g_hz[HDR_GET_SAMPLE_RATE(h)] >> (int)!HDR_TEST_MPEG1(h) >> (int)!HDR_TEST_NOT_MPEG25(h);
}

static unsigned hdr_frame_samples(const uint8_t *h)
{
    return HDR_IS_LAYER_1(h) ? 384 : (1152 >> (int)HDR_IS_FRAME_576(h));
}

static int hdr_frame_bytes(const uint8_t *h, int free_format_size)
{
    int frame_bytes = hdr_frame_samples(h) * hdr_bitrate_kbps(h) * 125 / hdr_sample_rate_hz(h);
    if (HDR_IS_LAYER_1(h))
        frame_bytes &= ~3;
    return frame_bytes ? frame_bytes : free_format_size;
}

static int hdr_padding(const uint8_t *h)
{
    return HDR_TEST_PADDING(h) ? (HDR_IS_LAYER_1(h) ? 4 : 1) : 0;
}

/* ---- Side information and scale factors ----------------------------- */

static int L3_read_side_info(bs_t *bs, L3_gr_info_t *gr, const uint8_t *hdr)
{
    static const uint8_t g_scf_long[8][23] = {
        { 6,6,6,6,6,6,8,10,12,14,16,20,24,28,32,38,46,52,60,68,58,54,0 },
        { 12,12,12,12,12,12,16,20,24,28,32,40,48,56,64,76,90,2,2,2,2,2,0 },
        { 6,6,6,6,6,6,8,10,12,14,16,20,24,28,32,38,46,52,60,68,58,54,0 },
        { 6,6,6,6,6,6,8,10,12,14,16,18,22,26,32,38,46,54,62,70,76,36,0 },
        { 6,6,6,6,6,6,8,10,12,14,16,20,24,28,32,38,46,52,60,68,58,54,0 },
        { 4,4,4,4,4,4,6,6,8,8,10,12,16,20,24,28,34,42,50,54,76,158,0 },
        { 4,4,4,4,4,4,6,6,6,8,10,12,16,18,22,28,34,40,46,54,54,192,0 },
        { 4,4,4,4,4,4,6,6,8,10,12,16,20,24,30,38,46,56,68,84,102,26,0 }
    };
    static const uint8_t g_scf_short[8][40] = {
        { 4,4,4,4,4,4,4,4,4,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,30,30,30,40,40,40,18,18,18,0 },
        { 8,8,8,8,8,8,8,8,8,12,12,12,16,16,16,20,20,20,24,24,24,28,28,28,36,36,36,2,2,2,2,2,2,2,2,2,26,26,26,0 },
        { 4,4,4,4,4,4,4,4,4,6,6,6,6,6,6,8,8,8,10,10,10,14,14,14,18,18,18,26,26,26,32,32,32,42,42,42,18,18,18,0 },
        { 4,4,4,4,4,4,4,4,4,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,32,32,32,44,44,44,12,12,12,0 },
        { 4,4,4,4,4,4,4,4,4,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,30,30,30,40,40,40,18,18,18,0 },
        { 4,4,4,4,4,4,4,4,4,4,4,4,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,22,22,22,30,30,30,56,56,56,0 },
        { 4,4,4,4,4,4,4,4,4,4,4,4,6,6,6,6,6,6,10,10,10,12,12,12,14,14,14,16,16,16,20,20,20,26,26,26,66,66,66,0 },
        { 4,4,4,4,4,4,4,4,4,4,4,4,6,6,6,8,8,8,12,12,12,16,16,16,20,20,20,26,26,26,34,34,34,42,42,42,12,12,12,0 }
    };
    static const uint8_t g_scf_mixed[8][40] = {
        { 6,6,6,6,6,6,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,30,30,30,40,40,40,18,18,18,0 },
        { 12,12,12,4,4,4,8,8,8,12,12,12,16,16,16,20,20,20,24,24,24,28,28,28,36,36,36,2,2,2,2,2,2,2,2,2,26,26,26,0 },
        { 6,6,6,6,6,6,6,6,6,6,6,6,8,8,8,10,10,10,14,14,14,18,18,18,26,26,26,32,32,32,42,42,42,18,18,18,0 },
        { 6,6,6,6,6,6,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,32,32,32,44,44,44,12,12,12,0 },
        { 6,6,6,6,6,6,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,24,24,24,30,30,30,40,40,40,18,18,18,0 },
        { 4,4,4,4,4,4,6,6,4,4,4,6,6,6,8,8,8,10,10,10,12,12,12,14,14,14,18,18,18,22,22,22,30,30,30,56,56,56,0 },
        { 4,4,4,4,4,4,6,6,4,4,4,6,6,6,6,6,6,10,10,10,12,12,12,14,14,14,16,16,16,20,20,20,26,26,26,66,66,66,0 },
        { 4,4,4,4,4,4,6,6,4,4,4,6,6,6,8,8,8,12,12,12,16,16,16,20,20,20,26,26,26,34,34,34,42,42,42,12,12,12,0 }
    };

    unsigned tables, scfsi = 0;
    int main_data_begin, part_23_sum = 0;
    int gr_count = HDR_IS_MONO(hdr) ? 1 : 2;
    int sr_idx = HDR_GET_MY_SAMPLE_RATE(hdr);
    sr_idx -= (sr_idx != 0);

    if (HDR_TEST_MPEG1(hdr)) {
        gr_count *= 2;
        main_data_begin = get_bits(bs, 9);
        scfsi = get_bits(bs, 7 + gr_count);
    } else {
        main_data_begin = get_bits(bs, 8 + gr_count) >> gr_count;
    }

    do {
        if (HDR_IS_MONO(hdr))
            scfsi <<= 4;
        gr->part_23_length = (uint16_t)get_bits(bs, 12);
        part_23_sum += gr->part_23_length;
        gr->big_values = (uint16_t)get_bits(bs, 9);
        if (gr->big_values > 288)
            return -1;
        gr->global_gain = (uint8_t)get_bits(bs, 8);
        gr->scalefac_compress = (uint16_t)get_bits(bs, HDR_TEST_MPEG1(hdr) ? 4 : 9);
        gr->sfbtab = g_scf_long[sr_idx];
        gr->n_long_sfb = 22;
        gr->n_short_sfb = 0;
        if (get_bits(bs, 1)) {
            gr->block_type = (uint8_t)get_bits(bs, 2);
            if (!gr->block_type)
                return -1;
            gr->mixed_block_flag = (uint8_t)get_bits(bs, 1);
            gr->region_count[0] = 7;
            gr->region_count[1] = 255;
            if (gr->block_type == SHORT_BLOCK_TYPE) {
                scfsi &= 0x0F0F;
                if (!gr->mixed_block_flag) {
                    gr->region_count[0] = 8;
                    gr->sfbtab = g_scf_short[sr_idx];
                    gr->n_long_sfb = 0;
                    gr->n_short_sfb = 39;
                } else {
                    gr->sfbtab = g_scf_mixed[sr_idx];
                    gr->n_long_sfb = HDR_TEST_MPEG1(hdr) ? 8 : 6;
                    gr->n_short_sfb = 30;
                }
            }
            tables = get_bits(bs, 10);
            tables <<= 5;
            gr->subblock_gain[0] = (uint8_t)get_bits(bs, 3);
            gr->subblock_gain[1] = (uint8_t)get_bits(bs, 3);
            gr->subblock_gain[2] = (uint8_t)get_bits(bs, 3);
        } else {
            gr->block_type = 0;
            gr->mixed_block_flag = 0;
            tables = get_bits(bs, 15);
            gr->region_count[0] = (uint8_t)get_bits(bs, 4);
            gr->region_count[1] = (uint8_t)get_bits(bs, 3);
            gr->region_count[2] = 255;
        }
        gr->table_select[0] = (uint8_t)(tables >> 10);
        gr->table_select[1] = (uint8_t)((tables >> 5) & 31);
        gr->table_select[2] = (uint8_t)((tables) & 31);
        gr->preflag = HDR_TEST_MPEG1(hdr) ? get_bits(bs, 1) : (gr->scalefac_compress >= 500);
        gr->scalefac_scale = (uint8_t)get_bits(bs, 1);
        gr->count1_table = (uint8_t)get_bits(bs, 1);
        gr->scfsi = (uint8_t)((scfsi >> 12) & 15);
        scfsi <<= 4;
        gr++;
    } while (--gr_count);

    if (part_23_sum + bs->pos > bs->limit + main_data_begin * 8)
        return -1;

    return main_data_begin;
}

static void L3_read_scalefactors(uint8_t *scf, uint8_t *ist_pos, const uint8_t *scf_size,
                                 const uint8_t *scf_count, bs_t *bitbuf, int scfsi)
{
    int i, k;
    for (i = 0; i < 4 && scf_count[i]; i++, scfsi *= 2) {
        int cnt = scf_count[i];
        if (scfsi & 8) {
            memcpy(scf, ist_pos, cnt);
        } else {
            int bits = scf_size[i];
            if (!bits) {
                memset(scf, 0, cnt);
                memset(ist_pos, 0, cnt);
            } else {
                int max_scf = (scfsi < 0) ? (1 << bits) - 1 : -1;
                for (k = 0; k < cnt; k++) {
                    int s = get_bits(bitbuf, bits);
                    ist_pos[k] = (uint8_t)(s == max_scf ? -1 : s);
                    scf[k] = (uint8_t)s;
                }
            }
        }
        ist_pos += cnt;
        scf += cnt;
    }
    scf[0] = scf[1] = scf[2] = 0;
}

/* The scale of a band whose exponent is e, in quarters of a power of 2.
 * mulh(x, 2^(r/4) * 2^30) is x * 2^(r/4) / 4, so a value x^(4/3) in Q25
 * times 2^(e/4) is mulh(it, m) shifted by (e >> 2) + FRAC - 23: right by
 * sh when that is negative, else left by up. A scale so large that a
 * value of 1 is over half of full scale is rare, so the left shift is a
 * pass of its own. */
static band_scale_t scale_of(int e)
{
    band_scale_t s;
    int q = (e >> 2) + (FRAC - 23);
    /* The largest value, 8206^(4/3) * 2^(3/4) in Q23, is below 2^41.1,
     * so from a shift of 42 on every value is below 1. */
    if (q < -42)
        q = -42;
    s.m = q == -42 ? 0 : g_pow2q_q30[e & 3];
    s.sh = q > 0 ? 0 : (q < -31 ? 31 : -q);
    s.shb = q > 0 ? -12 : -q - 12;
    s.up = q > 0 ? (q > 30 ? 30 : q) : 0;
    return s;
}

/* Returns whether a band needs L3_scale_up. */
static int L3_decode_scalefactors(const uint8_t *hdr, uint8_t *ist_pos, bs_t *bs,
                                  const L3_gr_info_t *gr, band_scale_t *scf, int ch)
{
    static const uint8_t g_scf_partitions[3][28] = {
        { 6,5,5, 5,6,5,5,5,6,5, 7,3,11,10,0,0, 7, 7, 7,0, 6, 6,6,3, 8, 8,5,0 },
        { 8,9,6,12,6,9,9,9,6,9,12,6,15,18,0,0, 6,15,12,0, 6,12,9,6, 6,18,9,0 },
        { 9,9,6,12,9,9,9,9,9,9,12,6,18,18,0,0,12,12,12,0,12, 9,9,6,15,12,9,0 }
    };
    const uint8_t *scf_partition = g_scf_partitions[!!gr->n_short_sfb + !gr->n_long_sfb];
    uint8_t scf_size[4], iscf[40];
    int i, scf_shift = gr->scalefac_scale + 1, gain_exp, scfsi = gr->scfsi, up = 0;

    if (HDR_TEST_MPEG1(hdr)) {
        static const uint8_t g_scfc_decode[16] = { 0,1,2,3, 12,5,6,7, 9,10,11,13, 14,15,18,19 };
        int part = g_scfc_decode[gr->scalefac_compress];
        scf_size[1] = scf_size[0] = (uint8_t)(part >> 2);
        scf_size[3] = scf_size[2] = (uint8_t)(part & 3);
    } else {
        static const uint8_t g_mod[6 * 4] = { 5,5,4,4,5,5,4,1,4,3,1,1,5,6,6,1,4,4,4,1,4,3,1,1 };
        int k, modprod, sfc, ist = HDR_TEST_I_STEREO(hdr) && ch;
        sfc = gr->scalefac_compress >> ist;
        for (k = ist * 3 * 4; sfc >= 0; sfc -= modprod, k += 4) {
            for (modprod = 1, i = 3; i >= 0; i--) {
                scf_size[i] = (uint8_t)(sfc / modprod % g_mod[k + i]);
                modprod *= g_mod[k + i];
            }
        }
        scf_partition += k;
        scfsi = -16;
    }
    L3_read_scalefactors(iscf, ist_pos, scf_size, scf_partition, bs, scfsi);

    if (gr->n_short_sfb) {
        int sh = 3 - scf_shift;
        for (i = 0; i < gr->n_short_sfb; i += 3) {
            iscf[gr->n_long_sfb + i + 0] += gr->subblock_gain[0] << sh;
            iscf[gr->n_long_sfb + i + 1] += gr->subblock_gain[1] << sh;
            iscf[gr->n_long_sfb + i + 2] += gr->subblock_gain[2] << sh;
        }
    } else if (gr->preflag) {
        static const uint8_t g_preamp[10] = { 1,1,1,1,2,2,3,3,3,2 };
        for (i = 0; i < 10; i++)
            iscf[11 + i] += g_preamp[i];
    }

    /* minimp3's gain: 2^(gain_exp/4), with its BITS_DEQUANTIZER_OUT of -1,
     * and the 1/sqrt(2) of mid/side stereo. */
    gain_exp = gr->global_gain - 4 - 210 - (HDR_IS_MS_STEREO(hdr) ? 2 : 0);
    for (i = 0; i < (int)(gr->n_long_sfb + gr->n_short_sfb); i++) {
        scf[i] = scale_of(gain_exp - (iscf[i] << scf_shift));
        up |= scf[i].up;
    }
    return up != 0;
}

/* ---- Dequantization and Huffman decoding ---------------------------- */

/* x^(4/3) in Q13 for 16 <= x <= 8206+: from the table below 256, and
 * else interpolated in it, between the points x >> s, and scaled by
 * 2^(4s/3) = 2^e * c. */
static int32_t pow43_q13(int x)
{
    static const int32_t g_cbrt2_q30[3] = { 1073741824, 1352829926, 1704458901 };
    int s, m, f, val, e;
    if (x < 256)
        return g_pow43_q13[x];
    s = 0;
    while ((x >> s) >= 256)
        s++;
    m = x >> s;
    f = x & ((1 << s) - 1);
    val = g_pow43_q13[m] + (((g_pow43_q13[m + 1] - g_pow43_q13[m]) * f) >> s);
    /* val < 2^24; val * 2^7 * c(Q30) / 2^32 = val * c * 2^5. */
    e = (4 * s) / 3;
    val = mulh(val << 7, g_cbrt2_q30[(4 * s) % 3]);
    return e >= 5 ? val << (e - 5) : val >> (5 - e);
}

/* sign * x^(4/3) for 0 <= x < 16, by the scale of its band but for up:
 * i is 16 + x for +x, and x for -x. */
static inline int32_t dequant_small(int i, int32_t m, int32_t sh)
{
    return mulh(g_pow43_q25[i], m) >> sh;
}

/* sign * x^(4/3) for x >= 16, by the scale of its band but for up. */
static int32_t dequant_big(int x, int negative, const band_scale_t *s)
{
    int32_t t = mulh(pow43_q13(x), s->m); /* x^(4/3) * 2^(r/4) in Q11 */
    int sh = s->shb;
    if (sh >= 0) {
        t >>= sh;
    } else {
        sh = -sh;
        t = t > (0x7FFFFFFF >> sh) ? 0x7FFFFFFF : t << sh;
    }
    return negative ? -t : t;
}

static void L3_huffman(int32_t *dst, bs_t *bs, const L3_gr_info_t *gr_info,
                       const band_scale_t *scf, int layer3gr_limit)
{
#include "huffman.h"

#define PEEK_BITS(n)  (bs_cache >> (32 - n))
#define FLUSH_BITS(n) { bs_cache <<= (n); bs_sh += (n); }
#define CHECK_BITS    while (bs_sh >= 0) { bs_cache |= (uint32_t)*bs_next_ptr++ << bs_sh; bs_sh -= 8; }
#define BSPOS         ((bs_next_ptr - bs->buf) * 8 - 24 + bs_sh)

    int32_t one = 0, m = 0, sh = 0;
    int ireg = 0, big_val_cnt = gr_info->big_values;
    const uint8_t *sfb = gr_info->sfbtab;
    const uint8_t *bs_next_ptr = bs->buf + bs->pos / 8;
    uint32_t bs_cache = (((bs_next_ptr[0] * 256u + bs_next_ptr[1]) * 256u + bs_next_ptr[2]) * 256u + bs_next_ptr[3]) << (bs->pos & 7);
    int pairs_to_decode, np, bs_sh = (bs->pos & 7) - 8;
    bs_next_ptr += 4;

    while (big_val_cnt > 0) {
        int tab_num = gr_info->table_select[ireg];
        int sfb_cnt = gr_info->region_count[ireg++];
        const int16_t *codebook = tabs + tabindex[tab_num];
        int linbits = g_linbits[tab_num];
        if (linbits) {
            do {
                np = *sfb++ / 2;
                pairs_to_decode = MINIMP3_MIN(big_val_cnt, np);
                m = scf->m;
                sh = scf->sh;
                do {
                    int j, w = 5;
                    int leaf = codebook[PEEK_BITS(w)];
                    while (leaf < 0) {
                        FLUSH_BITS(w);
                        w = leaf & 7;
                        leaf = codebook[PEEK_BITS(w) - (leaf >> 3)];
                    }
                    FLUSH_BITS(leaf >> 8);

                    for (j = 0; j < 2; j++, dst++, leaf >>= 4) {
                        int lsb = leaf & 0x0F;
                        if (lsb == 15) {
                            lsb += PEEK_BITS(linbits);
                            FLUSH_BITS(linbits);
                            CHECK_BITS;
                            *dst = dequant_big(lsb, (int32_t)bs_cache < 0, scf);
                        } else {
                            *dst = dequant_small(16 + lsb - 16 * (bs_cache >> 31), m, sh);
                        }
                        FLUSH_BITS(lsb ? 1 : 0);
                    }
                    CHECK_BITS;
                } while (--pairs_to_decode);
                scf++;
            } while ((big_val_cnt -= np) > 0 && --sfb_cnt >= 0);
        } else {
            do {
                np = *sfb++ / 2;
                pairs_to_decode = MINIMP3_MIN(big_val_cnt, np);
                m = scf->m;
                sh = scf->sh;
                scf++;
                do {
                    int j, w = 5;
                    int leaf = codebook[PEEK_BITS(w)];
                    while (leaf < 0) {
                        FLUSH_BITS(w);
                        w = leaf & 7;
                        leaf = codebook[PEEK_BITS(w) - (leaf >> 3)];
                    }
                    FLUSH_BITS(leaf >> 8);

                    for (j = 0; j < 2; j++, dst++, leaf >>= 4) {
                        int lsb = leaf & 0x0F;
                        *dst = dequant_small(16 + lsb - 16 * (bs_cache >> 31), m, sh);
                        FLUSH_BITS(lsb ? 1 : 0);
                    }
                    CHECK_BITS;
                } while (--pairs_to_decode);
            } while ((big_val_cnt -= np) > 0 && --sfb_cnt >= 0);
        }
    }

    /* The band where big_values ended goes on in the count1 region: its
     * scale is the last one taken, which minimp3 keeps in "one". */
    one = dequant_small(17, m, sh);
    for (np = 1 - big_val_cnt;; dst += 4) {
        const uint8_t *codebook_count1 = (gr_info->count1_table) ? tab33 : tab32;
        int leaf = codebook_count1[PEEK_BITS(4)];
        if (!(leaf & 8))
            leaf = codebook_count1[(leaf >> 3) + (bs_cache << 4 >> (32 - (leaf & 3)))];
        FLUSH_BITS(leaf & 7);
        if (BSPOS > layer3gr_limit)
            break;
#define RELOAD_SCALEFACTOR \
    if (!--np) { np = *sfb++ / 2; if (!np) break; one = dequant_small(17, scf->m, scf->sh); scf++; }
#define DEQ_COUNT1(s) \
    if (leaf & (128 >> s)) { dst[s] = ((int32_t)bs_cache < 0) ? -one : one; FLUSH_BITS(1) }
        RELOAD_SCALEFACTOR;
        DEQ_COUNT1(0);
        DEQ_COUNT1(1);
        RELOAD_SCALEFACTOR;
        DEQ_COUNT1(2);
        DEQ_COUNT1(3);
        CHECK_BITS;
    }

    bs->pos = layer3gr_limit;
}

/* Shifts the bands whose scale has an up left, saturating. */
static void L3_scale_up(int32_t *x, const uint8_t *sfb, const band_scale_t *scf)
{
    for (; *sfb; x += *sfb++, scf++) {
        int i, up = scf->up;
        int32_t lim = 0x7FFFFFFF >> up;
        if (!up)
            continue;
        for (i = 0; i < *sfb; i++)
            x[i] = x[i] > lim ? 0x7FFFFFFF : x[i] < -lim ? -0x7FFFFFFF : x[i] * (1 << up);
    }
}

/* ---- Stereo --------------------------------------------------------- */

static void L3_midside_stereo(int32_t *left, int n)
{
    int i;
    int32_t *right = left + 576;
    for (i = 0; i < n; i++) {
        int32_t a = left[i];
        int32_t b = right[i];
        left[i] = a + b;
        right[i] = a - b;
    }
}

/* kl and kr in Q30. */
static void L3_intensity_stereo_band(int32_t *left, int n, int32_t kl, int32_t kr)
{
    int i;
    for (i = 0; i < n; i++) {
        left[i + 576] = mulh(left[i], kr) * 4;
        left[i] = mulh(left[i], kl) * 4;
    }
}

static void L3_stereo_top_band(const int32_t *right, const uint8_t *sfb, int nbands, int max_band[3])
{
    int i, k;
    max_band[0] = max_band[1] = max_band[2] = -1;
    for (i = 0; i < nbands; i++) {
        for (k = 0; k < sfb[i]; k += 2) {
            if (right[k] != 0 || right[k + 1] != 0) {
                max_band[i % 3] = i;
                break;
            }
        }
        right += sfb[i];
    }
}

/* 2^(-n/4) in Q30. */
static int32_t pow2_neg_q4_q30(int n)
{
    int q = n >> 2;
    return q > 30 ? 0 : g_pow2nq_q30[n & 3] >> q;
}

static void L3_stereo_process(int32_t *left, const uint8_t *ist_pos, const uint8_t *sfb,
                              const uint8_t *hdr, int max_band[3], int mpeg2_sh)
{
    /* minimp3's g_pan in Q30, and times sqrt(2) for mid/side stereo. */
#define PAN(a, b) { QK(a, 2), QK(b, 2) }
    static const int32_t g_pan[7][2] = {
        PAN(0, 1), PAN(0.21132487, 0.78867513), PAN(0.36602540, 0.63397460), PAN(0.5, 0.5),
        PAN(0.63397460, 0.36602540), PAN(0.78867513, 0.21132487), PAN(1, 0)
    };
#define SQRT2 1.41421356
    static const int32_t g_pan_ms[7][2] = {
        PAN(0, SQRT2), PAN(0.21132487 * SQRT2, 0.78867513 * SQRT2), PAN(0.36602540 * SQRT2, 0.63397460 * SQRT2),
        PAN(0.5 * SQRT2, 0.5 * SQRT2), PAN(0.63397460 * SQRT2, 0.36602540 * SQRT2),
        PAN(0.78867513 * SQRT2, 0.21132487 * SQRT2), PAN(SQRT2, 0)
    };
    static const int32_t g_sqrt2_q30 = QK(SQRT2, 2);
    const uint8_t mpeg1 = HDR_TEST_MPEG1(hdr);
    unsigned i, max_pos = mpeg1 ? 7 : 64;

    for (i = 0; sfb[i]; i++) {
        unsigned ipos = ist_pos[i];
        if ((int)i > max_band[i % 3] && ipos < max_pos) {
            int32_t kl, kr;
            if (mpeg1) {
                const int32_t *k = HDR_TEST_MS_STEREO(hdr) ? g_pan_ms[ipos] : g_pan[ipos];
                kl = k[0];
                kr = k[1];
            } else {
                kl = 1 << 30;
                kr = pow2_neg_q4_q30((ipos + 1) >> 1 << mpeg2_sh);
                if (ipos & 1) {
                    kl = kr;
                    kr = 1 << 30;
                }
                if (HDR_TEST_MS_STEREO(hdr)) {
                    kl = mulh(kl, g_sqrt2_q30) * 4;
                    kr = mulh(kr, g_sqrt2_q30) * 4;
                }
            }
            L3_intensity_stereo_band(left, sfb[i], kl, kr);
        } else if (HDR_TEST_MS_STEREO(hdr)) {
            L3_midside_stereo(left, sfb[i]);
        }
        left += sfb[i];
    }
}

static void L3_intensity_stereo(int32_t *left, uint8_t *ist_pos, const L3_gr_info_t *gr, const uint8_t *hdr)
{
    int max_band[3], n_sfb = gr->n_long_sfb + gr->n_short_sfb;
    int i, max_blocks = gr->n_short_sfb ? 3 : 1;

    L3_stereo_top_band(left + 576, gr->sfbtab, n_sfb, max_band);
    if (gr->n_long_sfb)
        max_band[0] = max_band[1] = max_band[2] = MINIMP3_MAX(MINIMP3_MAX(max_band[0], max_band[1]), max_band[2]);
    for (i = 0; i < max_blocks; i++) {
        int default_pos = HDR_TEST_MPEG1(hdr) ? 3 : 0;
        int itop = n_sfb - max_blocks + i;
        int prev = itop - max_blocks;
        ist_pos[itop] = (uint8_t)(max_band[i] >= prev ? default_pos : ist_pos[prev]);
    }
    L3_stereo_process(left, ist_pos, gr->sfbtab, hdr, max_band, gr[1].scalefac_compress & 1);
}

/* ---- Reordering, aliasing, and the IMDCT ---------------------------- */

static void L3_reorder(int32_t *grbuf, int32_t *scratch, const uint8_t *sfb)
{
    int i, len;
    int32_t *src = grbuf, *dst = scratch;

    for (; 0 != (len = *sfb); sfb += 3, src += 2 * len) {
        for (i = 0; i < len; i++, src++) {
            *dst++ = src[0 * len];
            *dst++ = src[1 * len];
            *dst++ = src[2 * len];
        }
    }
    memcpy(grbuf, scratch, (dst - scratch) * sizeof(int32_t));
}

static void L3_antialias(int32_t *grbuf, int nbands)
{
    static const int32_t g_aa[2][8] = {
        { Q31(0.85749293), Q31(0.88174200), Q31(0.94962865), Q31(0.98331459), Q31(0.99551782), Q31(0.99916056), Q31(0.99989920), Q31(0.99999316) },
        { Q31(0.51449576), Q31(0.47173197), Q31(0.31337745), Q31(0.18191320), Q31(0.09457419), Q31(0.04096558), Q31(0.01419856), Q31(0.00369997) }
    };

    for (; nbands > 0; nbands--, grbuf += 18) {
        int i;
        for (i = 0; i < 8; i++) {
            int32_t u = grbuf[18 + i];
            int32_t d = grbuf[17 - i];
            grbuf[18 + i] = (mulh(u, g_aa[0][i]) - mulh(d, g_aa[1][i])) * 2;
            grbuf[17 - i] = (mulh(u, g_aa[1][i]) + mulh(d, g_aa[0][i])) * 2;
        }
    }
}

static void L3_dct3_9(int32_t *y)
{
    int32_t s0, s1, s2, s3, s4, s5, s6, s7, s8, t0, t2, t4;

    s0 = y[0]; s2 = y[2]; s4 = y[4]; s6 = y[6]; s8 = y[8];
    t0 = s0 + (s6 >> 1);
    s0 -= s6;
    t4 = MUL31(s4 + s2, Q31(0.93969262));
    t2 = MUL31(s8 + s2, Q31(0.76604444));
    s6 = MUL31(s4 - s8, Q31(0.17364818));
    s4 += s8 - s2;

    s2 = s0 - (s4 >> 1);
    y[4] = s4 + s0;
    s8 = t0 - t2 + s6;
    s0 = t0 - t4 + t2;
    s4 = t0 + t4 - s6;

    s1 = y[1]; s3 = y[3]; s5 = y[5]; s7 = y[7];

    s3 = MUL31(s3, Q31(0.86602540));
    t0 = MUL31(s5 + s1, Q31(0.98480775));
    t4 = MUL31(s5 - s7, Q31(0.34202014));
    t2 = MUL31(s1 + s7, Q31(0.64278761));
    s1 = MUL31(s1 - s5 - s7, Q31(0.86602540));

    s5 = t0 - s3 - t2;
    s7 = t4 - s3 - t0;
    s3 = t4 + s3 - t2;

    y[0] = s4 - s7;
    y[1] = s2 + s1;
    y[2] = s0 - s3;
    y[3] = s8 + s5;
    y[5] = s8 - s5;
    y[6] = s0 + s3;
    y[7] = s2 - s1;
    y[8] = s4 + s7;
}

static void L3_imdct36(int32_t *grbuf, int32_t *overlap, const int32_t *window, int nbands)
{
    int i, j;
    static const int32_t g_twid9[18] = {
        Q31(0.73727734), Q31(0.79335334), Q31(0.84339145), Q31(0.88701083), Q31(0.92387953), Q31(0.95371695), Q31(0.97629601), Q31(0.99144486), Q31(0.99904822),
        Q31(0.67559021), Q31(0.60876143), Q31(0.53729961), Q31(0.46174861), Q31(0.38268343), Q31(0.30070580), Q31(0.21643961), Q31(0.13052619), Q31(0.04361938)
    };

    for (j = 0; j < nbands; j++, grbuf += 18, overlap += 9) {
        int32_t co[9], si[9];
        co[0] = -grbuf[0];
        si[0] = grbuf[17];
        for (i = 0; i < 4; i++) {
            si[8 - 2 * i] = grbuf[4 * i + 1] - grbuf[4 * i + 2];
            co[1 + 2 * i] = grbuf[4 * i + 1] + grbuf[4 * i + 2];
            si[7 - 2 * i] = grbuf[4 * i + 4] - grbuf[4 * i + 3];
            co[2 + 2 * i] = -(grbuf[4 * i + 3] + grbuf[4 * i + 4]);
        }
        L3_dct3_9(co);
        L3_dct3_9(si);

        si[1] = -si[1];
        si[3] = -si[3];
        si[5] = -si[5];
        si[7] = -si[7];

        for (i = 0; i < 9; i++) {
            int32_t ovl = overlap[i];
            int32_t sum = (mulh(co[i], g_twid9[9 + i]) + mulh(si[i], g_twid9[0 + i])) * 2;
            overlap[i] = (mulh(co[i], g_twid9[0 + i]) - mulh(si[i], g_twid9[9 + i])) * 2;
            grbuf[i] = (mulh(ovl, window[0 + i]) - mulh(sum, window[9 + i])) * 2;
            grbuf[17 - i] = (mulh(ovl, window[9 + i]) + mulh(sum, window[0 + i])) * 2;
        }
    }
}

static void L3_idct3(int32_t x0, int32_t x1, int32_t x2, int32_t *dst)
{
    int32_t m1 = MUL31(x1, Q31(0.86602540));
    int32_t a1 = x0 - (x2 >> 1);
    dst[1] = x0 + x2;
    dst[0] = a1 + m1;
    dst[2] = a1 - m1;
}

static void L3_imdct12(int32_t *x, int32_t *dst, int32_t *overlap)
{
    static const int32_t g_twid3[6] = {
        Q31(0.79335334), Q31(0.92387953), Q31(0.99144486), Q31(0.60876143), Q31(0.38268343), Q31(0.13052619)
    };
    int32_t co[3], si[3];
    int i;

    L3_idct3(-x[0], x[6] + x[3], x[12] + x[9], co);
    L3_idct3(x[15], x[12] - x[9], x[6] - x[3], si);
    si[1] = -si[1];

    for (i = 0; i < 3; i++) {
        int32_t ovl = overlap[i];
        int32_t sum = (mulh(co[i], g_twid3[3 + i]) + mulh(si[i], g_twid3[0 + i])) * 2;
        overlap[i] = (mulh(co[i], g_twid3[0 + i]) - mulh(si[i], g_twid3[3 + i])) * 2;
        dst[i] = (mulh(ovl, g_twid3[2 - i]) - mulh(sum, g_twid3[5 - i])) * 2;
        dst[5 - i] = (mulh(ovl, g_twid3[5 - i]) + mulh(sum, g_twid3[2 - i])) * 2;
    }
}

static void L3_imdct_short(int32_t *grbuf, int32_t *overlap, int nbands)
{
    for (; nbands > 0; nbands--, overlap += 9, grbuf += 18) {
        int32_t tmp[18];
        memcpy(tmp, grbuf, sizeof(tmp));
        memcpy(grbuf, overlap, 6 * sizeof(int32_t));
        L3_imdct12(tmp, grbuf + 6, overlap + 6);
        L3_imdct12(tmp + 1, grbuf + 12, overlap + 6);
        L3_imdct12(tmp + 2, overlap, overlap + 6);
    }
}

static void L3_change_sign(int32_t *grbuf)
{
    int b, i;
    for (b = 0, grbuf += 18; b < 32; b += 2, grbuf += 36)
        for (i = 1; i < 18; i += 2)
            grbuf[i] = -grbuf[i];
}

static void L3_imdct_gr(int32_t *grbuf, int32_t *overlap, unsigned block_type, unsigned n_long_bands)
{
    static const int32_t g_mdct_window[2][18] = {
        { Q31(0.99904822), Q31(0.99144486), Q31(0.97629601), Q31(0.95371695), Q31(0.92387953), Q31(0.88701083), Q31(0.84339145), Q31(0.79335334), Q31(0.73727734),
          Q31(0.04361938), Q31(0.13052619), Q31(0.21643961), Q31(0.30070580), Q31(0.38268343), Q31(0.46174861), Q31(0.53729961), Q31(0.60876143), Q31(0.67559021) },
        { Q31(1), Q31(1), Q31(1), Q31(1), Q31(1), Q31(1), Q31(0.99144486), Q31(0.92387953), Q31(0.79335334),
          0, 0, 0, 0, 0, 0, Q31(0.13052619), Q31(0.38268343), Q31(0.60876143) }
    };
    if (n_long_bands) {
        L3_imdct36(grbuf, overlap, g_mdct_window[0], n_long_bands);
        grbuf += 18 * n_long_bands;
        overlap += 9 * n_long_bands;
    }
    if (block_type == SHORT_BLOCK_TYPE)
        L3_imdct_short(grbuf, overlap, 32 - n_long_bands);
    else
        L3_imdct36(grbuf, overlap, g_mdct_window[block_type == STOP_BLOCK_TYPE], 32 - n_long_bands);
}

/* ---- The bit reservoir and a granule -------------------------------- */

static void L3_save_reservoir(mp3d_t *h, mp3d_scratch_t *s)
{
    int pos = (s->bs.pos + 7) / 8u;
    int remains = s->bs.limit / 8u - pos;
    if (remains > MAX_BITRESERVOIR_BYTES) {
        pos += remains - MAX_BITRESERVOIR_BYTES;
        remains = MAX_BITRESERVOIR_BYTES;
    }
    if (remains > 0)
        memmove(h->reserv_buf, s->maindata + pos, remains);
    h->reserv = remains;
}

static int L3_restore_reservoir(mp3d_t *h, bs_t *bs, mp3d_scratch_t *s, int main_data_begin)
{
    int frame_bytes = (bs->limit - bs->pos) / 8;
    int bytes_have = MINIMP3_MIN(h->reserv, main_data_begin);
    memcpy(s->maindata, h->reserv_buf + MINIMP3_MAX(0, h->reserv - main_data_begin), MINIMP3_MIN(h->reserv, main_data_begin));
    memcpy(s->maindata + bytes_have, bs->buf + bs->pos / 8, frame_bytes);
    /* The Huffman decoder reads up to 4 bytes ahead. */
    memset(s->maindata + bytes_have + frame_bytes, 0, 8);
    bs_init(&s->bs, s->maindata, bytes_have + frame_bytes);
    return h->reserv >= main_data_begin;
}

static void L3_decode(mp3d_t *h, mp3d_scratch_t *s, L3_gr_info_t *gr_info, int nch)
{
    int ch;

    for (ch = 0; ch < nch; ch++) {
        int layer3gr_limit = s->bs.pos + gr_info[ch].part_23_length;
        int up = L3_decode_scalefactors(h->header, s->ist_pos[ch], &s->bs, gr_info + ch, s->scf, ch);
        L3_huffman(s->grbuf[ch], &s->bs, gr_info + ch, s->scf, layer3gr_limit);
        if (up)
            L3_scale_up(s->grbuf[ch], gr_info[ch].sfbtab, s->scf);
    }

    if (HDR_TEST_I_STEREO(h->header))
        L3_intensity_stereo(s->grbuf[0], s->ist_pos[1], gr_info, h->header);
    else if (HDR_IS_MS_STEREO(h->header))
        L3_midside_stereo(s->grbuf[0], 576);

    for (ch = 0; ch < nch; ch++, gr_info++) {
        int aa_bands = 31;
        int n_long_bands = (gr_info->mixed_block_flag ? 2 : 0) << (int)(HDR_GET_MY_SAMPLE_RATE(h->header) == 2);

        if (gr_info->n_short_sfb) {
            aa_bands = n_long_bands - 1;
            L3_reorder(s->grbuf[ch] + n_long_bands * 18, s->syn[0], gr_info->sfbtab + gr_info->n_long_sfb);
        }

        L3_antialias(s->grbuf[ch], aa_bands);
        L3_imdct_gr(s->grbuf[ch], h->mdct_overlap[ch], gr_info->block_type, n_long_bands);
        L3_change_sign(s->grbuf[ch]);
    }
}

/* ---- The synthesis filter bank -------------------------------------- */

/* minimp3's DCT-II of 32 points, for each of the n time slots. */
static void mp3d_DCT_II(int32_t *grbuf, int n)
{
    /* minimp3's g_sec, each as QK(c, k) and its k. */
#define SEC(c, k) { QK(c, k), k }
    static const struct { int32_t m, k; } g_sec[24] = {
        SEC(10.19000816, 5), SEC(0.50060302, 1), SEC(0.50241929, 1),
        SEC(3.40760851, 3), SEC(0.50547093, 1), SEC(0.52249861, 1),
        SEC(2.05778098, 3), SEC(0.51544732, 1), SEC(0.56694406, 1),
        SEC(1.48416460, 2), SEC(0.53104258, 1), SEC(0.64682180, 1),
        SEC(1.16943991, 2), SEC(0.55310392, 1), SEC(0.78815460, 1),
        SEC(0.97256821, 1), SEC(0.58293498, 1), SEC(1.06067765, 2),
        SEC(0.83934963, 1), SEC(0.62250412, 1), SEC(1.72244716, 2),
        SEC(0.74453628, 1), SEC(0.67480832, 1), SEC(5.10114861, 4)
    };
    int i, k;
    for (k = 0; k < n; k++) {
        int32_t t[4][8], *x, *y = grbuf + k;

        for (x = t[0], i = 0; i < 8; i++, x++) {
            int32_t x0 = y[i * 18];
            int32_t x1 = y[(15 - i) * 18];
            int32_t x2 = y[(16 + i) * 18];
            int32_t x3 = y[(31 - i) * 18];
            int32_t t0 = x0 + x3;
            int32_t t1 = x1 + x2;
            int32_t t2 = MULK(x1 - x2, g_sec[3 * i + 0].m, g_sec[3 * i + 0].k);
            int32_t t3 = MULK(x0 - x3, g_sec[3 * i + 1].m, g_sec[3 * i + 1].k);
            x[0] = t0 + t1;
            x[8] = MULK(t0 - t1, g_sec[3 * i + 2].m, g_sec[3 * i + 2].k);
            x[16] = t3 + t2;
            x[24] = MULK(t3 - t2, g_sec[3 * i + 2].m, g_sec[3 * i + 2].k);
        }
        for (x = t[0], i = 0; i < 4; i++, x += 8) {
            int32_t x0 = x[0], x1 = x[1], x2 = x[2], x3 = x[3], x4 = x[4], x5 = x[5], x6 = x[6], x7 = x[7], xt;
            xt = x0 - x7; x0 += x7;
            x7 = x1 - x6; x1 += x6;
            x6 = x2 - x5; x2 += x5;
            x5 = x3 - x4; x3 += x4;
            x4 = x0 - x3; x0 += x3;
            x3 = x1 - x2; x1 += x2;
            x[0] = x0 + x1;
            x[4] = MUL31(x0 - x1, Q31(0.70710677));
            x5 = x5 + x6;
            x6 = MUL31(x6 + x7, Q31(0.70710677));
            x7 = x7 + xt;
            x3 = MUL31(x3 + x4, Q31(0.70710677));
            x5 -= MUL31(x7, Q31(0.198912367)); /* rotate by PI/8 */
            x7 += MUL31(x5, Q31(0.382683432));
            x5 -= MUL31(x7, Q31(0.198912367));
            x0 = xt - x6; xt += x6;
            x[1] = MUL31(xt + x7, Q31(0.50979561));
            x[2] = MUL31(x4 + x3, Q31(0.54119611));
            x[3] = MUL31(x0 - x5, Q31(0.60134488));
            x[5] = MUL31(x0 + x5, Q31(0.89997619));
            x[6] = MULK(x4 - x3, QK(1.30656302, 2), 2);
            x[7] = MULK(xt - x7, QK(2.56291556, 3), 3);
        }
        for (i = 0; i < 7; i++, y += 4 * 18) {
            y[0 * 18] = t[0][i];
            y[1 * 18] = t[2][i] + t[3][i] + t[3][i + 1];
            y[2 * 18] = t[1][i] + t[1][i + 1];
            y[3 * 18] = t[2][i + 1] + t[3][i] + t[3][i + 1];
        }
        y[0 * 18] = t[0][7];
        y[1 * 18] = t[2][7] + t[3][7];
        y[2 * 18] = t[1][7];
        y[3 * 18] = t[3][7];
    }
}

/* The fraction bits of a sum of the window: a sample in Q(FRAC) times
 * the window in Q14, as mulh takes it, is the output in Q(FRAC - 18). */
#define OUTQ (FRAC - 18)

/* A sum of the window to a 16-bit sample. The 8 makes up for the mean
 * truncation of mulh, half a step for each of the 16 products. */
static int16_t mp3d_scale_pcm(int32_t a)
{
    a = (a + (1 << (OUTQ - 1)) + 8) >> OUTQ;
    if (a > 32767)
        return 32767;
    if (a < -32768)
        return -32768;
    return (int16_t)a;
}

/* minimp3's integer window, times 2^14. */
#define W(x) ((x) * 16384)

static void mp3d_synth_pair(int16_t *pcm, int nch, const int32_t *z)
{
    int32_t a;
    a  = mulh(z[14 * 64] - z[0], W(29));
    a += mulh(z[1 * 64] + z[13 * 64], W(213));
    a += mulh(z[12 * 64] - z[2 * 64], W(459));
    a += mulh(z[3 * 64] + z[11 * 64], W(2037));
    a += mulh(z[10 * 64] - z[4 * 64], W(5153));
    a += mulh(z[5 * 64] + z[9 * 64], W(6574));
    a += mulh(z[8 * 64] - z[6 * 64], W(37489));
    a += mulh(z[7 * 64], W(75038));
    pcm[0] = mp3d_scale_pcm(a);

    z += 2;
    a  = mulh(z[14 * 64], W(104));
    a += mulh(z[12 * 64], W(1567));
    a += mulh(z[10 * 64], W(9727));
    a += mulh(z[8 * 64], W(64019));
    a += mulh(z[6 * 64], W(-9975));
    a += mulh(z[4 * 64], W(-45));
    a += mulh(z[2 * 64], W(146));
    a += mulh(z[0 * 64], W(-5));
    pcm[16 * nch] = mp3d_scale_pcm(a);
}

static void mp3d_synth(int32_t *xl, int16_t *dstl, int nch, int32_t *lins)
{
    int i;
    int32_t *xr = xl + 576 * (nch - 1);
    int16_t *dstr = dstl + (nch - 1);

    static const int32_t g_win[] = {
        W(-1),W(26),W(-31),W(208),W(218),W(401),W(-519),W(2063),W(2000),W(4788),W(-5517),W(7134),W(5959),W(35640),W(-39336),W(74992),
        W(-1),W(24),W(-35),W(202),W(222),W(347),W(-581),W(2080),W(1952),W(4425),W(-5879),W(7640),W(5288),W(33791),W(-41176),W(74856),
        W(-1),W(21),W(-38),W(196),W(225),W(294),W(-645),W(2087),W(1893),W(4063),W(-6237),W(8092),W(4561),W(31947),W(-43006),W(74630),
        W(-1),W(19),W(-41),W(190),W(227),W(244),W(-711),W(2085),W(1822),W(3705),W(-6589),W(8492),W(3776),W(30112),W(-44821),W(74313),
        W(-1),W(17),W(-45),W(183),W(228),W(197),W(-779),W(2075),W(1739),W(3351),W(-6935),W(8840),W(2935),W(28289),W(-46617),W(73908),
        W(-1),W(16),W(-49),W(176),W(228),W(153),W(-848),W(2057),W(1644),W(3004),W(-7271),W(9139),W(2037),W(26482),W(-48390),W(73415),
        W(-2),W(14),W(-53),W(169),W(227),W(111),W(-919),W(2032),W(1535),W(2663),W(-7597),W(9389),W(1082),W(24694),W(-50137),W(72835),
        W(-2),W(13),W(-58),W(161),W(224),W(72),W(-991),W(2001),W(1414),W(2330),W(-7910),W(9592),W(70),W(22929),W(-51853),W(72169),
        W(-2),W(11),W(-63),W(154),W(221),W(36),W(-1064),W(1962),W(1280),W(2006),W(-8209),W(9750),W(-998),W(21189),W(-53534),W(71420),
        W(-2),W(10),W(-68),W(147),W(215),W(2),W(-1137),W(1919),W(1131),W(1692),W(-8491),W(9863),W(-2122),W(19478),W(-55178),W(70590),
        W(-3),W(9),W(-73),W(139),W(208),W(-29),W(-1210),W(1870),W(970),W(1388),W(-8755),W(9935),W(-3300),W(17799),W(-56778),W(69679),
        W(-3),W(8),W(-79),W(132),W(200),W(-57),W(-1283),W(1817),W(794),W(1095),W(-8998),W(9966),W(-4533),W(16155),W(-58333),W(68692),
        W(-4),W(7),W(-85),W(125),W(189),W(-83),W(-1356),W(1759),W(605),W(814),W(-9219),W(9959),W(-5818),W(14548),W(-59838),W(67629),
        W(-4),W(7),W(-91),W(117),W(177),W(-106),W(-1428),W(1698),W(402),W(545),W(-9416),W(9916),W(-7154),W(12980),W(-61289),W(66494),
        W(-5),W(6),W(-97),W(111),W(163),W(-127),W(-1498),W(1634),W(185),W(288),W(-9585),W(9838),W(-8540),W(11455),W(-62684),W(65290)
    };
    int32_t *zlin = lins + 15 * 64;
    const int32_t *w = g_win;

    zlin[4 * 15] = xl[18 * 16];
    zlin[4 * 15 + 1] = xr[18 * 16];
    zlin[4 * 15 + 2] = xl[0];
    zlin[4 * 15 + 3] = xr[0];

    zlin[4 * 31] = xl[1 + 18 * 16];
    zlin[4 * 31 + 1] = xr[1 + 18 * 16];
    zlin[4 * 31 + 2] = xl[1];
    zlin[4 * 31 + 3] = xr[1];

    mp3d_synth_pair(dstr, nch, lins + 4 * 15 + 1);
    mp3d_synth_pair(dstr + 32 * nch, nch, lins + 4 * 15 + 64 + 1);
    mp3d_synth_pair(dstl, nch, lins + 4 * 15);
    mp3d_synth_pair(dstl + 32 * nch, nch, lins + 4 * 15 + 64);

    for (i = 14; i >= 0; i--) {
#define LOAD(k) int32_t w0 = *w++; int32_t w1 = *w++; int32_t *vz = &zlin[4 * i - k * 64]; int32_t *vy = &zlin[4 * i - (15 - k) * 64];
#define S0(k) { int j; LOAD(k); for (j = 0; j < 4; j++) b[j]  = mulh(vz[j], w1) + mulh(vy[j], w0), a[j]  = mulh(vz[j], w0) - mulh(vy[j], w1); }
#define S1(k) { int j; LOAD(k); for (j = 0; j < 4; j++) b[j] += mulh(vz[j], w1) + mulh(vy[j], w0), a[j] += mulh(vz[j], w0) - mulh(vy[j], w1); }
#define S2(k) { int j; LOAD(k); for (j = 0; j < 4; j++) b[j] += mulh(vz[j], w1) + mulh(vy[j], w0), a[j] += mulh(vy[j], w1) - mulh(vz[j], w0); }
        int32_t a[4], b[4];

        zlin[4 * i] = xl[18 * (31 - i)];
        zlin[4 * i + 1] = xr[18 * (31 - i)];
        zlin[4 * i + 2] = xl[1 + 18 * (31 - i)];
        zlin[4 * i + 3] = xr[1 + 18 * (31 - i)];
        zlin[4 * (i + 16)] = xl[1 + 18 * (1 + i)];
        zlin[4 * (i + 16) + 1] = xr[1 + 18 * (1 + i)];
        zlin[4 * (i - 16) + 2] = xl[18 * (1 + i)];
        zlin[4 * (i - 16) + 3] = xr[18 * (1 + i)];

        S0(0) S2(1) S1(2) S2(3) S1(4) S2(5) S1(6) S2(7)

        dstr[(15 - i) * nch] = mp3d_scale_pcm(a[1]);
        dstr[(17 + i) * nch] = mp3d_scale_pcm(b[1]);
        dstl[(15 - i) * nch] = mp3d_scale_pcm(a[0]);
        dstl[(17 + i) * nch] = mp3d_scale_pcm(b[0]);
        dstr[(47 - i) * nch] = mp3d_scale_pcm(a[3]);
        dstr[(49 + i) * nch] = mp3d_scale_pcm(b[3]);
        dstl[(47 - i) * nch] = mp3d_scale_pcm(a[2]);
        dstl[(49 + i) * nch] = mp3d_scale_pcm(b[2]);
    }
}

static void mp3d_synth_granule(int32_t *qmf_state, int32_t *grbuf, int nbands, int nch, int16_t *pcm, int32_t *lins)
{
    int i;
    for (i = 0; i < nch; i++)
        mp3d_DCT_II(grbuf + 576 * i, nbands);

    memcpy(lins, qmf_state, sizeof(int32_t) * 15 * 64);
    memset(lins + 15 * 64, 0, sizeof(int32_t) * 64 * nbands);

    for (i = 0; i < nbands; i += 2)
        mp3d_synth(grbuf + i, pcm + 32 * nch * i, nch, lins + i * 64);

    if (nch == 1) {
        for (i = 0; i < 15 * 64; i += 2)
            qmf_state[i] = lins[nbands * 64 + i];
    } else {
        memcpy(qmf_state, lins + nbands * 64, sizeof(int32_t) * 15 * 64);
    }
}

/* ---- Frames --------------------------------------------------------- */

static int hdr_is_null(const uint8_t *hdr)
{
    return !hdr[0] && !hdr[1] && !hdr[2] && !hdr[3];
}

static int hdr_is_id3v1(const uint8_t *hdr, int bytes_left)
{
    return 128 == bytes_left && hdr[0] == 'T' && hdr[1] == 'A' && hdr[2] == 'G';
}

static int mp3d_match_frame(const uint8_t *hdr, int mp3_bytes, int frame_bytes)
{
    int i, nmatch;
    for (i = 0, nmatch = 0; nmatch < MAX_FRAME_SYNC_MATCHES; nmatch++) {
        i += hdr_frame_bytes(hdr + i, frame_bytes) + hdr_padding(hdr + i);
        if (i + HDR_SIZE > mp3_bytes)
            return nmatch > 0;
        if (hdr_is_null(hdr + i) || hdr_is_id3v1(hdr + i, mp3_bytes - i))
            return nmatch > 0;
        if (!hdr_compare(hdr, hdr + i))
            return 0;
    }
    return 1;
}

static int mp3d_find_frame(const uint8_t *mp3, int mp3_bytes, int *free_format_bytes, int *ptr_frame_bytes)
{
    int i, k;
    for (i = 0; i < mp3_bytes - HDR_SIZE; i++, mp3++) {
        if (hdr_valid(mp3)) {
            int frame_bytes = hdr_frame_bytes(mp3, *free_format_bytes);
            int frame_and_padding = frame_bytes + hdr_padding(mp3);

            for (k = HDR_SIZE; !frame_bytes && k < MAX_FREE_FORMAT_FRAME_SIZE && i + 2 * k < mp3_bytes - HDR_SIZE; k++) {
                if (hdr_compare(mp3, mp3 + k)) {
                    int fb = k - hdr_padding(mp3);
                    int nextfb = fb + hdr_padding(mp3 + k);
                    if (i + k + nextfb + HDR_SIZE > mp3_bytes || !hdr_compare(mp3, mp3 + k + nextfb))
                        continue;
                    frame_and_padding = k;
                    frame_bytes = fb;
                    *free_format_bytes = fb;
                }
            }
            if ((frame_bytes && i + frame_and_padding <= mp3_bytes &&
                 mp3d_match_frame(mp3, mp3_bytes - i, frame_bytes)) ||
                (!i && frame_and_padding == mp3_bytes)) {
                *ptr_frame_bytes = frame_and_padding;
                return i;
            }
            *free_format_bytes = 0;
        }
    }
    *ptr_frame_bytes = 0;
    return mp3_bytes;
}

void mp3d_init(mp3d_t *dec)
{
    dec->header[0] = 0;
}

int mp3d_decode_frame(mp3d_t *dec, const uint8_t *mp3, int mp3_bytes, int16_t *pcm, mp3d_info_t *info)
{
    int i = 0, igr, frame_size = 0, success = 1;
    const uint8_t *hdr;
    bs_t bs_frame[1];
    mp3d_scratch_t *scratch = &g_scratch;
    memset(scratch->ist_pos, 0, sizeof(scratch->ist_pos));

    if (mp3_bytes > 4 && dec->header[0] == 0xff && hdr_compare(dec->header, mp3)) {
        frame_size = hdr_frame_bytes(mp3, dec->free_format_bytes) + hdr_padding(mp3);
        if (frame_size != mp3_bytes && (frame_size + HDR_SIZE > mp3_bytes || !hdr_compare(mp3, mp3 + frame_size)))
            frame_size = 0;
    }
    if (!frame_size) {
        memset(dec, 0, sizeof(mp3d_t));
        i = mp3d_find_frame(mp3, mp3_bytes, &dec->free_format_bytes, &frame_size);
        if (!frame_size || i + frame_size > mp3_bytes) {
            info->frame_bytes = i;
            return 0;
        }
    }

    hdr = mp3 + i;
    memcpy(dec->header, hdr, HDR_SIZE);
    info->frame_bytes = i + frame_size;
    info->frame_offset = i;
    info->channels = HDR_IS_MONO(hdr) ? 1 : 2;
    info->hz = hdr_sample_rate_hz(hdr);
    info->layer = 4 - HDR_GET_LAYER(hdr);
    info->bitrate_kbps = hdr_bitrate_kbps(hdr);

    if (!pcm)
        return hdr_frame_samples(hdr);
    if (info->layer != 3)
        return 0;

    bs_init(bs_frame, hdr + HDR_SIZE, frame_size - HDR_SIZE);
    if (HDR_IS_CRC(hdr))
        get_bits(bs_frame, 16);

    {
        int main_data_begin = L3_read_side_info(bs_frame, scratch->gr_info, hdr);
        if (main_data_begin < 0 || bs_frame->pos > bs_frame->limit) {
            mp3d_init(dec);
            return 0;
        }
        success = L3_restore_reservoir(dec, bs_frame, scratch, main_data_begin);
        if (success) {
            for (igr = 0; igr < (HDR_TEST_MPEG1(hdr) ? 2 : 1); igr++, pcm += 576 * info->channels) {
                memset(scratch->grbuf, 0, sizeof(scratch->grbuf));
                L3_decode(dec, scratch, scratch->gr_info + igr * info->channels, info->channels);
                mp3d_synth_granule(dec->qmf_state, scratch->grbuf[0], 18, info->channels, pcm, scratch->syn[0]);
            }
        }
        L3_save_reservoir(dec, scratch);
    }
    return success * hdr_frame_samples(dec->header);
}

int mp3d_id3v2_size(const uint8_t *buf, int bytes)
{
    if (bytes >= 10 && buf[0] == 'I' && buf[1] == 'D' && buf[2] == '3' &&
        !((buf[6] | buf[7] | buf[8] | buf[9]) & 0x80)) {
        int size = (((buf[6] & 0x7f) << 21) | ((buf[7] & 0x7f) << 14) |
                    ((buf[8] & 0x7f) << 7) | (buf[9] & 0x7f)) + 10;
        if (buf[5] & 16)
            size += 10; /* a footer */
        return size;
    }
    return 0;
}
