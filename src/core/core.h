/* core.h: the results of MP3CORE.BIN's calls (README.md, "How the two
 * talk"). An error is negative: the monitor's, -1 to -16 for the card
 * and its files (NiceMonMEGA65's doc/PROGRAMMING.md, "The monitor's
 * error codes"), or the core's own, from -100.
 */
#ifndef CORE_H
#define CORE_H

/* Init's result: the version of the core, major in bits 15..8. */
#define CORE_VERSION 0x0003

/* Play's result at the end of the track, once its last sample played.
 * Play's other results are 0 or more, the seconds played, or an error
 * of -2 or less. */
#define CORE_END (-1)

/* Init's result when the system has no sample player. */
#define CORE_E_NO_INIT   (-1)

#define CORE_E_NO_PLAYER (-100) /* no sample player, or no Init before */
#define CORE_E_NOT_OPEN  (-101) /* no track open */
#define CORE_E_NOT_AUDIO (-102) /* neither a RIFF WAVE file nor MPEG audio */
#define CORE_E_FORMAT    (-103) /* not PCM of 8 or 16 bits, mono or stereo */
#define CORE_E_RATE      (-104) /* a rate outside 1000 to 48000 Hz */
#define CORE_E_NO_DATA   (-105) /* no data chunk */
/* Play's for the monitor's -1, no card in the slot, which would read as
 * the end of the track. */
#define CORE_E_NO_CARD   (-106)
#define CORE_E_LAYER     (-107) /* MPEG audio of Layer I or II */

#endif
