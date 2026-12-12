#ifndef IPLAY_CONVERT_H
#define IPLAY_CONVERT_H
#include "Decode.h"
typedef struct IPConverter IPConverter;
/** Borrow a decoder and convert its original rate to the active device rate. */
IPConverter *IPConvertOpen(IPDecoder *decoder, unsigned rate);
/** Fill interleaved signed stereo PCM16. Returns frames, zero at EOF or -1 on failure. */
int IPConvert(IPConverter *c, int16_t *pcm, unsigned frames);
void IPConvertClose(IPConverter *c);
#endif
