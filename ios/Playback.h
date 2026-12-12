#ifndef IPLAY_PLAYBACK_H
#define IPLAY_PLAYBACK_H
#include <stdbool.h>
#include <stdint.h>

typedef struct IPRing IPRing;
typedef enum { IPBuffering, IPPlaying, IPPaused, IPEnded } IPPlaybackState;

/** Allocate a fixed-size FIFO of stereo PCM16 frames, with one producer and one consumer. */
IPRing *IPCreateRing(unsigned capacity);
void IPDestroyRing(IPRing *ring);
/** Return the number of buffered frames. */
unsigned IPAvailable(const IPRing *ring);
/** Copy as many complete frames as fit, returning the number accepted. */
unsigned IPWrite(IPRing *ring, const int16_t *pcm, unsigned frames);
/** Real-time consumer. Pad underflow with silence and return the number of actual frames. */
unsigned IPRender(IPRing *ring, int16_t *pcm, unsigned frames);
/** Start or restart after prebuffering. Short tracks can play as soon as decoding finishes. */
IPPlaybackState IPState(bool paused, bool finished, bool running, unsigned available, unsigned threshold);
#endif
