#include "Decode.h"
#include <FLAC/stream_decoder.h>
#include <stdlib.h>
#include <string.h>

struct IPDecoder {
    FLAC__StreamDecoder *flac;
    IPRead read;
    void *source;
    uint8_t input[65536];
    unsigned pos, end;
    unsigned rate, channels, bits, first, frames;
    uint64_t total, decoded;
    bool failed;
    int32_t block[2 * FLAC__MAX_BLOCK_SIZE];
};

static FLAC__StreamDecoderReadStatus pull(const FLAC__StreamDecoder *unused, FLAC__byte *buffer,
                                          size_t *bytes, void *data) {
    (void)unused;
    IPDecoder *d = data;
    if (d->pos == d->end) {
        int got = d->read(d->source, d->input, sizeof d->input);
        if (got <= 0 || (unsigned)got > sizeof d->input) {
            *bytes = 0;
            if (!got) return FLAC__STREAM_DECODER_READ_STATUS_END_OF_STREAM;
            d->failed = true;
            return FLAC__STREAM_DECODER_READ_STATUS_ABORT;
        }
        d->pos = 0;
        d->end = (unsigned)got;
    }
    if (*bytes > d->end - d->pos) *bytes = d->end - d->pos;
    memcpy(buffer, d->input + d->pos, *bytes);
    d->pos += (unsigned)*bytes;
    return FLAC__STREAM_DECODER_READ_STATUS_CONTINUE;
}

static void metadata(const FLAC__StreamDecoder *unused, const FLAC__StreamMetadata *meta, void *data) {
    (void)unused;
    IPDecoder *d = data;
    if (meta->type != FLAC__METADATA_TYPE_STREAMINFO) return;
    const FLAC__StreamMetadata_StreamInfo *info = &meta->data.stream_info;
    d->rate = info->sample_rate;
    d->channels = info->channels;
    d->bits = info->bits_per_sample;
    d->total = info->total_samples;
}

static FLAC__StreamDecoderWriteStatus decoded(const FLAC__StreamDecoder *unused, const FLAC__Frame *frame,
                                             const FLAC__int32 *const buffers[], void *data) {
    (void)unused;
    IPDecoder *d = data;
    const FLAC__FrameHeader *h = &frame->header;
    if (h->channels != d->channels || h->sample_rate != d->rate || h->bits_per_sample != d->bits ||
        !h->blocksize || h->blocksize > FLAC__MAX_BLOCK_SIZE || d->failed ||
        (d->total && d->decoded + h->blocksize > d->total)) {
        d->failed = true;
        return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT;
    }
    unsigned shift = 32 - d->bits;
    for (unsigned i = 0; i < h->blocksize; ++i) {
        d->block[2*i] = (int32_t)((uint32_t)buffers[0][i] << shift);
        d->block[2*i+1] = (int32_t)((uint32_t)buffers[d->channels-1][i] << shift);
    }
    d->first = 0;
    d->frames = h->blocksize;
    d->decoded += h->blocksize;
    return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE;
}

static void invalid(const FLAC__StreamDecoder *unused, FLAC__StreamDecoderErrorStatus error, void *data) {
    (void)unused;
    (void)error;
    ((IPDecoder *)data)->failed = true;
}

IPDecoder *IPDecoderOpen(IPRead read, void *source) {
    IPDecoder *d = calloc(1, sizeof *d);
    if (!d) return NULL;
    d->read = read;
    d->source = source;
    d->flac = FLAC__stream_decoder_new();
    if (!d->flac || FLAC__stream_decoder_init_stream(d->flac, pull, NULL, NULL, NULL, NULL,
            decoded, metadata, invalid, d) != FLAC__STREAM_DECODER_INIT_STATUS_OK ||
        !FLAC__stream_decoder_process_until_end_of_metadata(d->flac) || d->failed ||
        d->channels < 1 || d->channels > 2 || !d->rate || d->bits < 4 || d->bits > 32) {
        IPDecoderClose(d);
        return NULL;
    }
    return d;
}

unsigned IPSourceRate(const IPDecoder *d) { return d->rate; }

int IPDecode(IPDecoder *d, int32_t *pcm, unsigned capacity) {
    while (!d->failed && d->first == d->frames) {
        if (FLAC__stream_decoder_get_state(d->flac) == FLAC__STREAM_DECODER_END_OF_STREAM)
            return (!d->decoded || (d->total && d->decoded != d->total)) ? -1 : 0;
        if (!FLAC__stream_decoder_process_single(d->flac)) return -1;
    }
    if (d->failed) return -1;
    unsigned count = d->frames - d->first;
    if (count > capacity) count = capacity;
    memcpy(pcm, d->block + 2*d->first, count * 2 * sizeof *pcm);
    d->first += count;
    return (int)count;
}

void IPDecoderClose(IPDecoder *d) {
    if (!d) return;
    if (d->flac) FLAC__stream_decoder_delete(d->flac);
    free(d);
}
