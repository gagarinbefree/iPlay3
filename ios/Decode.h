#ifndef IPLAY_DECODE_H
#define IPLAY_DECODE_H
#include <stdint.h>

typedef struct IPDecoder IPDecoder;
/** Return the byte count, zero at EOF, or a negative value on error or cancellation. */
typedef int (*IPRead)(void *source, uint8_t *dest, unsigned capacity);
/** Read STREAMINFO and reject unsupported input before preparing the audio device. */
IPDecoder *IPDecoderOpen(IPRead read, void *source);
/** Sample rate of the original stream, in Hz. */
unsigned IPSourceRate(const IPDecoder *d);
/** Pull up to capacity stereo frames, signed 32-bit interleaved, with mono duplicated.
 * Returns zero at complete EOF and -1 on a corrupt or incomplete stream. */
int IPDecode(IPDecoder *d, int32_t *pcm, unsigned capacity);
/** Release decoder resources. The caller still owns the byte source. */
void IPDecoderClose(IPDecoder *d);
#endif
