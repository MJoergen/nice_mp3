/* core.c: the player of MP3CORE.BIN, which BASIC calls with USR.
 *
 * Each call is a function of nice_cpu's ABI.md, with its words in R1 to
 * R4 and its result in R1, reached through the jump table of core.nasm
 * at CORE (README.md, "How the two talk"). This is step 2 of the plan:
 * the player of a WAV file, 8 or 16 bits, mono or stereo, through the
 * sample player of nice_cpu's DEVICES.md §12.7. The decoder comes in
 * step 4, behind the same calls.
 *
 * The file is read through the monitor's entries of mon.h, one byte a
 * word, into a buffer of words. The state is static: the core keeps it
 * from one call to the next, as nothing clears a library module's
 * memory but core_init.
 */
#include <stdint.h>
#include <string.h>

#include <nice.h>

#include "mon.h"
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

/* The bytes of the file, one a word, as mon_fs_read gives them. */
#define READ_WORDS 2048

static struct {
    int ready;          /* core_init found the sample player */
    int handle;         /* the file's handle, or -1 */
    int rate;           /* the sample rate in Hz */
    int channels;       /* 1 or 2 */
    int bytes;          /* bytes a sample of one channel: 1 or 2 */
    int align;          /* bytes a sample of all channels */
    uint32_t data_pos;  /* the file position of the first sample */
    uint32_t data_left; /* the bytes of samples not yet read */
    uint32_t total;     /* the samples of the file */
    uint32_t written;   /* the samples given to the FIFO, counted from 0 */
    int started;        /* the rate is set, and the samples play */
    int paused;
    int at_end;         /* every sample is in the FIFO */
    int underruns;
    int32_t gain;       /* the volume, Q15 */
    int rpos, rlen;     /* the unread words of rbuf */
} s;

static unsigned rbuf[READ_WORDS];

/* The volume's steps: 0 is silence, 15 full, and each step between is
 * 3 dB, 2^(v/2 - 7.5) in Q15. */
static const int32_t g_gain[16] = {
    0, 274, 388, 549, 776, 1097, 1552, 2195,
    3104, 4390, 6208, 8780, 12417, 17560, 24834, 32768
};

/* Reads the next bytes of samples into rbuf, a whole number of samples.
 * Returns the bytes read, 0 at the end, or an error. */
static int fill(void)
{
    unsigned want = READ_WORDS - READ_WORDS % (unsigned)s.align;
    int got;
    if (want > s.data_left)
        want = s.data_left;
    if (want == 0)
        return 0;
    got = mon_fs_read(s.handle, mon_words(rbuf), want);
    if (got < 0)
        return got;
    got -= got % s.align;
    s.data_left -= got;
    if (got == 0)
        s.data_left = 0; /* the file is shorter than its data chunk */
    s.rpos = 0;
    s.rlen = got;
    return got;
}

/* The next bytes of the header, into dst, from the file at its position:
 * fewer at its end. */
static int header_bytes(uint8_t *dst, int n)
{
    int i, got = mon_fs_read(s.handle, mon_words(rbuf), (unsigned)n);
    if (got < 0)
        return got;
    for (i = 0; i < got; i++)
        dst[i] = (uint8_t)rbuf[i];
    return got;
}

static uint32_t le32(const uint8_t *p)
{
    return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static unsigned le16(const uint8_t *p)
{
    return p[0] | (unsigned)p[1] << 8;
}

/* Reads the chunks of a RIFF WAVE file up to its data chunk. Returns 0,
 * or an error. */
static int read_wav_header(void)
{
    uint8_t h[16];
    uint32_t pos = 12;
    int have_fmt = 0;
    if (header_bytes(h, 12) != 12 || memcmp(h, "RIFF", 4) || memcmp(h + 8, "WAVE", 4))
        return CORE_E_NOT_WAV;
    for (;;) {
        uint32_t size;
        int got = header_bytes(h, 8);
        if (got < 0)
            return got;
        if (got != 8)
            return have_fmt ? CORE_E_NO_DATA : CORE_E_NOT_WAV;
        size = le32(h + 4);
        pos += 8;
        if (!memcmp(h, "fmt ", 4)) {
            unsigned tag, bits;
            if (size < 16 || header_bytes(h, 16) != 16)
                return CORE_E_NOT_WAV;
            tag = le16(h);
            s.channels = (int)le16(h + 2);
            s.rate = (int)le32(h + 4);
            bits = le16(h + 14);
            if (tag != 1 || (bits != 8 && bits != 16) || s.channels < 1 || s.channels > 2)
                return CORE_E_FORMAT;
            if (s.rate < 1000 || s.rate > 48000)
                return CORE_E_RATE;
            s.bytes = (int)bits / 8;
            s.align = s.bytes * s.channels;
            have_fmt = 1;
            pos += 16;
            size -= 16;
        } else if (!memcmp(h, "data", 4)) {
            if (!have_fmt)
                return CORE_E_NOT_WAV;
            s.data_pos = pos;
            s.data_left = size - size % (uint32_t)s.align;
            s.total = s.data_left / (uint32_t)s.align;
            return 0;
        }
        /* The rest of the chunk, and its pad byte. */
        pos += size + (size & 1);
        got = mon_fs_seek(s.handle, pos);
        if (got < 0)
            return got;
    }
}

/* The next sample of the buffer as a word of the FIFO: left in bits
 * 31..16, right in 15..0, at the volume. */
static uint32_t next_sample(void)
{
    const unsigned *p = rbuf + s.rpos;
    int32_t l, r;
    if (s.bytes == 2) {
        l = (int16_t)(p[0] | p[1] << 8);
        r = s.channels == 2 ? (int16_t)(p[2] | p[3] << 8) : l;
    } else {
        l = ((int32_t)p[0] - 128) * 256;
        r = s.channels == 2 ? ((int32_t)p[1] - 128) * 256 : l;
    }
    s.rpos += s.align;
    l = (l * s.gain) >> 15;
    r = (r * s.gain) >> 15;
    return (uint32_t)l << 16 | ((uint32_t)r & 0xFFFF);
}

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
    s.rlen = s.rpos = 0;
    s.written = 0;
    s.underruns = 0;
    s.paused = 0;
    e = read_wav_header();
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
        unsigned n;
        if (s.rpos >= s.rlen) {
            int got;
            if (nice_peek(TIME_LO) - t0 > PLAY_MICROS)
                break;
            got = fill();
            if (got < 0)
                return got == CORE_END ? CORE_E_NO_CARD : got;
            if (got == 0) {
                s.at_end = 1;
                break;
            }
        }
        n = (unsigned)(s.rlen - s.rpos) / (unsigned)s.align;
        if (n > room)
            n = room;
        room -= n;
        s.written += n;
        while (n--)
            nice_poke(PCM_DATA, next_sample());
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
    uint32_t sample;
    int e;
    (void)frames; /* the frames of a VBR MP3 file's Xing header */
    if (s.handle < 0)
        return CORE_E_NOT_OPEN;
    sample = second < 0 ? 0 : (uint32_t)second * (uint32_t)s.rate;
    if (sample > s.total)
        sample = s.total;
    e = mon_fs_seek(s.handle, s.data_pos + sample * (uint32_t)s.align);
    if (e < 0)
        return e;
    player_reset();
    s.data_left = (s.total - sample) * (uint32_t)s.align;
    s.written = sample;
    s.rpos = s.rlen = 0;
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
