/* core.c: the player of MP3CORE.BIN, which BASIC calls with USR.
 *
 * Each call is a function of nice_cpu's ABI.md, with its words in R1 to
 * R4 and its result in R1, reached through the jump table of core.nasm
 * at CORE (README.md, "How the two talk"). It plays an MP3 file, through
 * the decoder of src/decoder, or a WAV file of 8 or 16 bits, mono or
 * stereo, through the sample player of nice_cpu's DEVICES.md §12.7.
 *
 * The file is read through the monitor's entries of mon.h into a buffer
 * of bytes: mon_fs_read writes a byte a word, and the address it gets is
 * the buffer's in the byte window of DEVICES.md §9, so that each word it
 * writes is one byte of the buffer. The state is static: the core keeps
 * it from one call to the next, as nothing clears a library module's
 * memory but core_init.
 */
#include <stdint.h>
#include <string.h>

#include <nice.h>

#include "mon.h"
#include "mp3dec.h"
#include "core.h"

#define EXPORT(name) __attribute__((export_name(#name)))

/* The sound of DEVICES.md §12. */
#define OPM_STATUS 0xFFFFFF09u
#define PCM_DATA   0xFFFFFF0Au
#define PCM_RATE   0xFFFFFF0Bu
#define PCM_STATUS 0xFFFFFF0Cu
#define PCM_RESET  0x80000000u
#define PCM_UNDERRUN 0x8000u
#define PCM_COUNT(s) ((s) & 0x1FFFu)
#define PCM_DEPTH  4096
#define TIME_LO    0xFFFFFF44u

/* How long a call of Play may fill the FIFO, in microseconds. */
#define PLAY_MICROS 50000u

/* The bytes of the file. An MP3 file's buffer is filled up again when
 * fewer than REFILL_BELOW bytes are left, so that the longest frame,
 * 2304 bytes of a free format, and the next headers that the decoder
 * compares with it, are always in it. A WAV file's is read READ_WAV
 * bytes at a time, which a read that is 2 KB long makes cheapest. */
#define BUF_BYTES    16384
#define REFILL_BELOW 8192
#define READ_WAV     2048

enum { KIND_WAV = 1, KIND_MP3 = 2 };

/* put_mp3's result when Play's time is over: below every error. */
#define LATER (-1000)

static struct {
    int ready;          /* core_init found the sample player */
    int handle;         /* the file's handle, or -1 */
    int kind;           /* KIND_WAV or KIND_MP3 */
    int rate;           /* the sample rate in Hz */
    uint32_t written;   /* the samples given to the FIFO, counted from 0 */
    int started;        /* the rate is set, and the samples play */
    int paused;
    int at_end;         /* every sample is in the FIFO */
    int underruns;
    int32_t gain;       /* the volume, Q15 */
    int pos, len;       /* the unread bytes of buf */
    int eof;            /* the file has no more bytes to read */
    /* A WAV file. */
    int channels;       /* 1 or 2 */
    int bytes;          /* bytes a sample of one channel: 1 or 2 */
    int align;          /* bytes a sample of all channels */
    uint32_t data_pos;  /* the file position of the first sample */
    uint32_t data_left; /* the bytes of samples not yet read */
    uint32_t total;     /* the samples of the file */
    /* An MP3 file. */
    uint32_t first;     /* the file position of the first frame of sound */
    uint32_t vbr_base;  /* that of the frame of the Xing or VBRI header */
    uint32_t size;      /* the file's size */
    int spf;            /* the samples of a frame: 1152 or 576 */
    int kbps;           /* the bit rate of the first frame */
    uint32_t frames;    /* the frames of the file from its Xing or VBRI header, or 0 */
    uint32_t vbr_bytes; /* the bytes of its frames from that header, or 0 */
    int has_toc;        /* toc holds the Xing header's table */
    uint8_t toc[100];
    int pcm_n, pcm_pos; /* the samples of each channel in pcm, and the next */
    int pcm_ch;         /* the channels in pcm */
} s;

static uint8_t buf[BUF_BYTES];
static mp3d_t dec;
static int16_t pcm[MP3D_MAX_SAMPLES_PER_FRAME];

/* The volume's steps: 0 is silence, 15 full, and each step between is
 * 3 dB, 2^(v/2 - 7.5) in Q15. */
static const int32_t g_gain[16] = {
    0, 274, 388, 549, 776, 1097, 1552, 2195,
    3104, 4390, 6208, 8780, 12417, 17560, 24834, 32768
};

/* The address of the bytes at p for mon_fs_read: in the byte window,
 * 0x20000000 and 4 times the address of the word, and the byte in it. */
static unsigned mon_bytes(const uint8_t *p)
{
    return 0x20000000u + 4 * mon_words((const unsigned *)(const void *)p) + ((uintptr_t)p & 3);
}

/* Reads up to n bytes of the file into buf at its end. Returns the
 * bytes read, 0 at the end of the file, or an error. */
static int read_more(int n)
{
    int got;
    if (n > BUF_BYTES - s.len)
        n = BUF_BYTES - s.len;
    if (n <= 0)
        return 0;
    got = mon_fs_read(s.handle, mon_bytes(buf + s.len), (unsigned)n);
    if (got < 0)
        return got;
    if (got == 0)
        s.eof = 1;
    s.len += got;
    return got;
}

/* Moves the unread bytes to the start of buf, and fills it. 0, or an
 * error. */
static int refill(void)
{
    int got;
    if (s.pos > 0) {
        memmove(buf, buf + s.pos, (size_t)(s.len - s.pos));
        s.len -= s.pos;
        s.pos = 0;
    }
    while (!s.eof && s.len < BUF_BYTES) {
        got = read_more(BUF_BYTES - s.len);
        if (got < 0)
            return got;
    }
    return 0;
}

static uint32_t le32(const uint8_t *p)
{
    return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static unsigned le16(const uint8_t *p)
{
    return p[0] | (unsigned)p[1] << 8;
}

static uint32_t be32(const uint8_t *p)
{
    return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}

/* ---- WAV ---- */

/* The next n bytes of the header of a WAV file, into buf from 0: fewer
 * at its end. */
static int header_bytes(int n)
{
    s.len = 0;
    s.eof = 0;
    return read_more(n);
}

/* Reads the chunks of a RIFF WAVE file, whose first 12 bytes are read,
 * up to its data chunk. Returns 0, or an error. */
static int read_wav_header(void)
{
    uint32_t pos = 12;
    int have_fmt = 0;
    if (memcmp(buf + 8, "WAVE", 4))
        return CORE_E_NOT_AUDIO;
    for (;;) {
        uint32_t size;
        int got = header_bytes(8);
        if (got < 0)
            return got;
        if (got != 8)
            return have_fmt ? CORE_E_NO_DATA : CORE_E_NOT_AUDIO;
        size = le32(buf + 4);
        pos += 8;
        if (!memcmp(buf, "fmt ", 4)) {
            unsigned tag, bits;
            if (size < 16 || header_bytes(16) != 16)
                return CORE_E_NOT_AUDIO;
            tag = le16(buf);
            s.channels = (int)le16(buf + 2);
            s.rate = (int)le32(buf + 4);
            bits = le16(buf + 14);
            if (tag != 1 || (bits != 8 && bits != 16) || s.channels < 1 || s.channels > 2)
                return CORE_E_FORMAT;
            if (s.rate < 1000 || s.rate > 48000)
                return CORE_E_RATE;
            s.bytes = (int)bits / 8;
            s.align = s.bytes * s.channels;
            have_fmt = 1;
            pos += 16;
            size -= 16;
        } else if (!memcmp(buf, "data", 4)) {
            if (!have_fmt)
                return CORE_E_NOT_AUDIO;
            s.data_pos = pos;
            s.data_left = size - size % (uint32_t)s.align;
            s.total = s.data_left / (uint32_t)s.align;
            s.len = s.pos = 0;
            return 0;
        }
        /* The rest of the chunk, and its pad byte. */
        pos += size + (size & 1);
        got = mon_fs_seek(s.handle, pos);
        if (got < 0)
            return got;
    }
}

/* Reads the next bytes of samples into buf, a whole number of samples.
 * Returns the bytes read, 0 at the end, or an error. */
static int fill_wav(void)
{
    unsigned want = READ_WAV - READ_WAV % (unsigned)s.align;
    int got;
    if (want > s.data_left)
        want = s.data_left;
    if (want == 0)
        return 0;
    got = mon_fs_read(s.handle, mon_bytes(buf), want);
    if (got < 0)
        return got;
    got -= got % s.align;
    s.data_left -= got;
    if (got == 0)
        s.data_left = 0; /* the file is shorter than its data chunk */
    s.pos = 0;
    s.len = got;
    return got;
}

/* A sample as a word of the FIFO: left in bits 31..16, right in 15..0,
 * at the volume. */
static uint32_t fifo_word(int32_t l, int32_t r)
{
    l = (l * s.gain) >> 15;
    r = (r * s.gain) >> 15;
    return (uint32_t)l << 16 | ((uint32_t)r & 0xFFFF);
}

/* Up to room samples of buf into the FIFO. Returns the samples, 0 at
 * the end, or an error. */
static int put_wav(unsigned room)
{
    unsigned n, i;
    if (s.pos >= s.len) {
        int got = fill_wav();
        if (got <= 0)
            return got;
    }
    n = (unsigned)(s.len - s.pos) / (unsigned)s.align;
    if (n > room)
        n = room;
    for (i = 0; i < n; i++) {
        const uint8_t *p = buf + s.pos;
        int32_t l, r;
        if (s.bytes == 2) {
            l = (int16_t)le16(p);
            r = s.channels == 2 ? (int16_t)le16(p + 2) : l;
        } else {
            l = ((int32_t)p[0] - 128) * 256;
            r = s.channels == 2 ? ((int32_t)p[1] - 128) * 256 : l;
        }
        s.pos += s.align;
        nice_poke(PCM_DATA, fifo_word(l, r));
    }
    return (int)n;
}

/* ---- MP3 ---- */

/* The Xing or Info header, or the VBRI header, of the first frame, at
 * buf + at, whose size is n bytes: the frames, the bytes, and the
 * table of a file of a variable bit rate. Returns 1 when the frame has
 * one, and holds no sound. */
static int read_vbr_header(int at, int n)
{
    const uint8_t *h = buf + at;
    int mpeg1 = h[1] & 0x08, mono = (h[3] >> 6) == 3;
    int x = 4 + (h[1] & 1 ? 0 : 2) + (mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17));
    if (x + 8 <= n && (!memcmp(h + x, "Xing", 4) || !memcmp(h + x, "Info", 4))) {
        uint32_t flags = be32(h + x + 4);
        x += 8;
        if (flags & 1 && x + 4 <= n) {
            s.frames = be32(h + x);
            x += 4;
        }
        if (flags & 2 && x + 4 <= n) {
            s.vbr_bytes = be32(h + x);
            x += 4;
        }
        if (flags & 4 && x + 100 <= n) {
            memcpy(s.toc, h + x, 100);
            s.has_toc = 1;
        }
        return 1;
    }
    if (36 + 18 <= n && !memcmp(h + 36, "VBRI", 4)) {
        s.vbr_bytes = be32(h + 36 + 10);
        s.frames = be32(h + 36 + 14);
        return 1;
    }
    return 0;
}

/* Finds the first frame of an MP3 file, whose first 12 bytes are in
 * buf, after its ID3v2 tag. Returns 0, or an error. */
static int read_mp3_header(void)
{
    mp3d_info_t info;
    uint32_t tag = (uint32_t)mp3d_id3v2_size(buf, s.len);
    unsigned words[2];
    int e, n;
    e = mon_fs_size(s.handle, mon_words(words));
    if (e < 0)
        return e;
    s.size = words[1];
    if (tag) {
        e = mon_fs_seek(s.handle, tag);
        if (e < 0)
            return e;
        s.len = 0;
        s.eof = 0;
    }
    s.pos = 0;
    e = refill();
    if (e < 0)
        return e;
    mp3d_init(&dec);
    n = mp3d_decode_frame(&dec, buf, s.len, NULL, &info);
    if (n == 0)
        return CORE_E_NOT_AUDIO;
    if (info.layer != 3)
        return CORE_E_LAYER;
    s.rate = info.hz;
    s.spf = n;
    s.kbps = info.bitrate_kbps;
    s.pos = info.frame_offset;
    s.vbr_base = tag + (uint32_t)s.pos;
    if (read_vbr_header(info.frame_offset, info.frame_bytes - info.frame_offset))
        s.pos = info.frame_bytes;
    s.first = tag + (uint32_t)s.pos;
    mp3d_init(&dec);
    return 0;
}

/* Decodes the next frame into pcm. Returns its samples a channel, 0 at
 * the end of the file, or an error. */
static int decode_next(void)
{
    mp3d_info_t info;
    for (;;) {
        int n;
        if (s.len - s.pos < REFILL_BELOW && !s.eof) {
            int e = refill();
            if (e < 0)
                return e;
        }
        if (s.pos >= s.len)
            return 0;
        n = mp3d_decode_frame(&dec, buf + s.pos, s.len - s.pos, pcm, &info);
        if (!info.frame_bytes)
            return 0;
        s.pos += info.frame_bytes;
        if (n) {
            s.pcm_n = n;
            s.pcm_pos = 0;
            s.pcm_ch = info.channels;
            return n;
        }
    }
}

/* Up to room samples of pcm into the FIFO, decoding the next frame
 * first when pcm is used up, unless the time of Play since t0 is over.
 * Returns the samples, 0 at the end, LATER when the time is over, or an
 * error. */
static int put_mp3(unsigned room, unsigned t0)
{
    unsigned n, i;
    const int16_t *p;
    if (s.pcm_pos >= s.pcm_n) {
        int got;
        if (nice_peek(TIME_LO) - t0 > PLAY_MICROS)
            return LATER;
        got = decode_next();
        if (got <= 0)
            return got;
    }
    n = (unsigned)(s.pcm_n - s.pcm_pos);
    if (n > room)
        n = room;
    p = pcm + s.pcm_pos * s.pcm_ch;
    if (s.pcm_ch == 2)
        for (i = 0; i < n; i++, p += 2)
            nice_poke(PCM_DATA, fifo_word(p[0], p[1]));
    else
        for (i = 0; i < n; i++, p++)
            nice_poke(PCM_DATA, fifo_word(p[0], p[0]));
    s.pcm_pos += (int)n;
    return (int)n;
}

/* The file position of second's frame, of an MP3 file whose frames
 * that BASIC read from its Xing header are frames. Sets s.written to the
 * sample of second, as the frame is found only about. A Xing or VBRI header counts its bytes and its
 * table from the start of its own frame, as LAME writes them. Without
 * one, the frames are those that BASIC gives, and the bytes those after
 * the tag. */
static uint32_t mp3_position(uint32_t second, uint32_t frames)
{
    uint32_t frame = (uint32_t)((uint64_t)second * (uint32_t)s.rate / (uint32_t)s.spf);
    uint32_t base = s.frames ? s.vbr_base : s.first;
    uint32_t bytes = s.vbr_bytes ? s.vbr_bytes : s.size - base;
    uint64_t at;
    if (s.frames)
        frames = s.frames;
    s.written = second * (uint32_t)s.rate;
    if (frames) {
        if (frame >= frames)
            return s.size;
        if (s.has_toc) {
            /* The table gives the position of each hundredth of the
             * time in 256ths of the bytes; between two entries, the
             * position is taken in a straight line. */
            uint32_t x = (uint32_t)((uint64_t)frame * 25600 / frames);
            uint32_t i = x >> 8, f = x & 255;
            uint32_t a = s.toc[i], b = i < 99 ? s.toc[i + 1] : 256;
            at = ((uint64_t)a * 256 + (b - a) * f) * bytes / 65536;
        } else {
            at = (uint64_t)bytes * frame / frames;
        }
    } else {
        at = (uint64_t)frame * (uint32_t)s.spf * (uint32_t)s.kbps * 125 / (uint32_t)s.rate;
    }
    at += frames ? base : s.first;
    return at < s.size ? (uint32_t)at : s.size;
}

/* ---- The calls ---- */

static void player_reset(void)
{
    nice_poke(PCM_STATUS, PCM_RESET);
    s.started = 0;
    s.at_end = 0;
}

static void close_track(void)
{
    if (s.handle >= 0)
        mon_fs_close(s.handle);
    s.handle = -1;
    player_reset();
}

EXPORT(core_init) int core_init(void)
{
    memset(&s, 0, sizeof(s));
    s.handle = -1;
    s.gain = g_gain[15];
    /* The sound reads 0x2151 in the top of OPM_STATUS, and the player
     * a depth in the top of PCM_STATUS (DEVICES.md §12.7). */
    if ((nice_peek(OPM_STATUS) >> 16) != 0x2151 || nice_peek(PCM_STATUS) == 0)
        return CORE_E_NO_INIT;
    s.ready = 1;
    player_reset();
    return CORE_VERSION;
}

EXPORT(core_open) int core_open(unsigned path)
{
    int h, e;
    if (!s.ready)
        return CORE_E_NO_PLAYER;
    close_track();
    h = mon_fs_open(path, 0);
    if (h < 0)
        return h;
    s.handle = h;
    s.written = 0;
    s.underruns = 0;
    s.paused = 0;
    s.pcm_n = s.pcm_pos = 0;
    s.frames = s.vbr_bytes = 0;
    s.has_toc = 0;
    e = header_bytes(12);
    if (e >= 0)
        e = e == 12 && !memcmp(buf, "RIFF", 4) ? (s.kind = KIND_WAV, read_wav_header())
                                               : (s.kind = KIND_MP3, read_mp3_header());
    if (e < 0) {
        close_track();
        return e;
    }
    return s.rate;
}

EXPORT(core_play) int core_play(void)
{
    unsigned status, room, t0;
    if (s.handle < 0)
        return CORE_E_NOT_OPEN;
    status = nice_peek(PCM_STATUS);
    if ((status & PCM_UNDERRUN) && s.started) {
        if (!s.at_end)
            s.underruns++;
        nice_poke(PCM_STATUS, 0);
    }
    room = PCM_DEPTH - PCM_COUNT(status);
    t0 = nice_peek(TIME_LO);
    while (room > 0 && !s.at_end) {
        int n;
        if (s.kind == KIND_WAV) {
            if (s.pos >= s.len && nice_peek(TIME_LO) - t0 > PLAY_MICROS)
                break;
            n = put_wav(room);
        } else {
            n = put_mp3(room, t0);
            if (n == LATER)
                break;
        }
        if (n < 0)
            return n == CORE_END ? CORE_E_NO_CARD : n;
        if (n == 0) {
            s.at_end = 1;
            break;
        }
        room -= (unsigned)n;
        s.written += (unsigned)n;
    }
    status = nice_peek(PCM_STATUS);
    if (!s.started && !s.paused && (room == 0 || s.at_end)) {
        /* The FIFO first, then the rate, then the flag (§12.7). */
        nice_poke(PCM_RATE, (unsigned)s.rate);
        nice_poke(PCM_STATUS, 0);
        s.started = 1;
    }
    if (s.at_end && PCM_COUNT(status) == 0 && s.started)
        return CORE_END;
    return (int)((s.written - PCM_COUNT(status)) / (unsigned)s.rate);
}

EXPORT(core_pause) int core_pause(int pause)
{
    if (s.handle < 0)
        return CORE_E_NOT_OPEN;
    s.paused = pause != 0;
    if (s.started)
        nice_poke(PCM_RATE, s.paused ? 0u : (unsigned)s.rate);
    return 0;
}

EXPORT(core_seek) int core_seek(int second, int frames)
{
    uint32_t sec = second < 0 ? 0 : (uint32_t)second, at;
    int e;
    if (s.handle < 0)
        return CORE_E_NOT_OPEN;
    if (s.kind == KIND_WAV) {
        uint32_t sample = sec * (uint32_t)s.rate;
        if (sample > s.total)
            sample = s.total;
        at = s.data_pos + sample * (uint32_t)s.align;
        s.data_left = (s.total - sample) * (uint32_t)s.align;
        s.written = sample;
    } else {
        at = mp3_position(sec, frames < 0 ? 0 : (uint32_t)frames);
        mp3d_init(&dec);
        s.pcm_n = s.pcm_pos = 0;
    }
    e = mon_fs_seek(s.handle, at);
    if (e < 0)
        return e;
    player_reset();
    s.pos = s.len = 0;
    s.eof = 0;
    return 0;
}

EXPORT(core_volume) int core_volume(int v)
{
    if (v < 0)
        v = 0;
    if (v > 15)
        v = 15;
    s.gain = g_gain[v];
    return 0;
}

EXPORT(core_stop) int core_stop(void)
{
    close_track();
    return 0;
}

EXPORT(core_underruns) int core_underruns(void)
{
    return s.underruns;
}
