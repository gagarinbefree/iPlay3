#include "Playback.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct IPRing {
    atomic_uint read, write;
    unsigned size;
    int16_t samples[];
};

IPRing *IPCreateRing(unsigned capacity) {
    if (!capacity || capacity > 4000000) return NULL;
    IPRing *r = calloc(1, sizeof *r + (capacity + 1) * 4);
    if (!r) return NULL;
    r->size = capacity + 1;
    atomic_init(&r->read, 0);
    atomic_init(&r->write, 0);
    return r;
}

void IPDestroyRing(IPRing *r) { free(r); }

unsigned IPAvailable(const IPRing *r) {
    unsigned start = atomic_load_explicit(&r->read, memory_order_acquire);
    unsigned end = atomic_load_explicit(&r->write, memory_order_acquire);
    return end >= start ? end - start : r->size - start + end;
}

unsigned IPWrite(IPRing *r, const int16_t *pcm, unsigned frames) {
    unsigned room = r->size - 1 - IPAvailable(r);
    if (frames > room) frames = room;
    unsigned pos = atomic_load_explicit(&r->write, memory_order_relaxed);
    unsigned first = frames > r->size - pos ? r->size - pos : frames;
    memcpy(r->samples + 2*pos, pcm, first*4);
    if (frames > first) memcpy(r->samples, pcm + 2*first, (frames-first)*4);
    atomic_store_explicit(&r->write, (pos+frames) % r->size, memory_order_release);
    return frames;
}

unsigned IPRender(IPRing *r, int16_t *pcm, unsigned frames) {
    unsigned n = IPAvailable(r);
    if (n > frames) n = frames;
    unsigned pos = atomic_load_explicit(&r->read, memory_order_relaxed);
    unsigned first = n > r->size - pos ? r->size - pos : n;
    memcpy(pcm, r->samples + 2*pos, first*4);
    if (n > first) memcpy(pcm + 2*first, r->samples, (n-first)*4);
    if (n < frames) memset(pcm + 2*n, 0, (frames-n)*4);
    atomic_store_explicit(&r->read, (pos+n) % r->size, memory_order_release);
    return n;
}

IPPlaybackState IPState(bool paused, bool finished, bool running, unsigned available, unsigned threshold) {
    if (finished && !available) return IPEnded;
    if (paused) return IPPaused;
    if (available && (running || finished || available >= threshold)) return IPPlaying;
    return IPBuffering;
}
