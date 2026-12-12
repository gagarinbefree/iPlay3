#include "Decode.h"
#include "Playback.h"
#ifdef __APPLE__
#include "Convert.h"
#endif
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct { FILE *file; int limit; } Source;
static int readPart(void *context, uint8_t *dest, unsigned capacity) {
    Source *src = context;
    if (src->limit == 0) return -1;
    if (src->limit > 0) src->limit--;
    if (capacity > 73) capacity = 73;
    return (int)fread(dest, 1, capacity, src->file);
}

static void checkFile(const char *name, unsigned channels, int limit) {
    Source src = {NULL, limit};
#ifdef _WIN32
    assert(!fopen_s(&src.file, name, "rb"));
#else
    src.file = fopen(name, "rb");
#endif
    assert(src.file);
    IPDecoder *decoder = IPDecoderOpen(readPart, &src);
    if (channels > 2) {
        assert(!decoder);
        fclose(src.file);
        return;
    }
    assert(decoder && IPSourceRate(decoder) == (channels == 1 ? 44100 : 96000));
    int32_t pcm[2*513];
    int frames = 0, n;
    while ((n = IPDecode(decoder, pcm, 513)) > 0) {
        assert(n <= 513);
        for (int i=0; i<n; ++i, ++frames) {
            int sample = ((frames*31)%2001 - 1000)*(channels == 1 ? 65536 : 2003*256);
            assert(pcm[2*i] == sample);
            assert(pcm[2*i+1] == (channels == 1 ? sample : -sample));
        }
    }
    if (limit > 0) assert(n < 0);
    else assert(n == 0 && frames == 12001);
    IPDecoderClose(decoder);
    fclose(src.file);
}

#ifdef __APPLE__
static void checkConversion(unsigned rate) {
    Source src = {fopen("tools/fixtures/test-2.flac", "rb"), -1};
    assert(src.file);
    IPDecoder *decoder = IPDecoderOpen(readPart, &src);
    assert(decoder);
    IPConverter *converter = IPConvertOpen(decoder, rate);
    assert(converter);
    int16_t pcm[2 * 1024];
    int n, frames = 0, peak = 0;
    while ((n = IPConvert(converter, pcm, 1024)) > 0) {
        assert(n <= 1024);
        for (int i=0; i<n; ++i) {
            if (pcm[2*i] > peak) peak = pcm[2*i];
            int sum = pcm[2*i] + pcm[2*i+1];
            assert(sum > -10 && sum < 10);
        }
        frames += n;
    }
    int expected = (int)(12001.0 * rate / 96000);
    assert(n == 0 && peak > 1000 && frames >= expected - 2 && frames <= expected + 2);
    IPConvertClose(converter);
    IPDecoderClose(decoder);
    fclose(src.file);
    printf("Core Audio: 96000 to %u, %d PCM16 frames\n",rate,frames);
}
#endif

int main(void) {
#ifdef __APPLE__
    checkConversion(44100);
    checkConversion(48000);
    checkConversion(96000);
#endif
    checkFile("tools/fixtures/test-1.flac", 1, -1);
    checkFile("tools/fixtures/test-2.flac", 2, -1);
    checkFile("tools/fixtures/test-6.flac", 6, -1);
    checkFile("tools/fixtures/test-2.flac", 2, 17);
    IPRing *ring = IPCreateRing(5);
    int16_t data[] = {1,-1,2,-2,3,-3,4,-4,5,-5};
    int16_t out[12];
    assert(ring && IPWrite(ring,data,4)==4 && IPAvailable(ring)==4);
    assert(IPRender(ring,out,3)==3 && !memcmp(data,out,12));
    assert(IPWrite(ring,data,5)==4 && IPAvailable(ring)==5);
    assert(IPRender(ring,out,6)==5);
    assert(out[0]==4 && out[1]==-4 && !memcmp(out+2,data,16));
    assert(out[10]==0 && out[11]==0 && !IPAvailable(ring));
    IPDestroyRing(ring);
    assert(IPState(false,false,false,5,10) == IPBuffering);
    assert(IPState(false,false,false,10,10) == IPPlaying);
    assert(IPState(false,false,true,5,10) == IPPlaying);
    assert(IPState(true,false,true,5,10) == IPPaused);
    assert(IPState(false,true,false,2,10) == IPPlaying);
    assert(IPState(false,true,true,0,10) == IPEnded);
    assert(IPState(false,false,true,0,10) == IPBuffering);
    puts("FLAC fidelity, short reads, SMB failure, mono, stereo, multichannel, ring and pause OK");
    return 0;
}
