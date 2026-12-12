#include "Convert.h"
#include <AudioToolbox/AudioToolbox.h>
#include <stdlib.h>

struct IPConverter {
    IPDecoder *decoder;
    AudioConverterRef converter;
    int32_t source[2*4096];
};

static OSStatus supply(AudioConverterRef converter, UInt32 *packets, AudioBufferList *list,
                       AudioStreamPacketDescription **desc, void *context) {
    (void)converter;
    (void)desc;
    IPConverter *c = context;
    int n = IPDecode(c->decoder, c->source, *packets < 4096 ? *packets : 4096);
    *packets = n > 0 ? (UInt32)n : 0;
    list->mNumberBuffers = 1;
    list->mBuffers[0] = (AudioBuffer){2, *packets * 8, c->source};
    return n < 0 ? kAudio_ParamError : noErr;
}

IPConverter *IPConvertOpen(IPDecoder *decoder, unsigned rate) {
    IPConverter *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->decoder = decoder;
    AudioStreamBasicDescription input = {
        .mSampleRate = IPSourceRate(decoder), .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsPacked | kAudioFormatFlagIsSignedInteger,
        .mFramesPerPacket = 1, .mChannelsPerFrame = 2, .mBitsPerChannel = 32,
        .mBytesPerPacket = 8, .mBytesPerFrame = 8
    };
    AudioStreamBasicDescription output = input;
    output.mSampleRate = rate;
    output.mBitsPerChannel = 16;
    output.mBytesPerFrame = output.mBytesPerPacket = 4;
    if (AudioConverterNew(&input, &output, &c->converter) != noErr) {
        free(c);
        return NULL;
    }
    if (rate != IPSourceRate(decoder)) {
        UInt32 quality = kAudioConverterQuality_High;
        AudioConverterSetProperty(c->converter, kAudioConverterSampleRateConverterQuality,
                                  sizeof quality, &quality);
    }
    return c;
}

int IPConvert(IPConverter *c, int16_t *pcm, unsigned frames) {
    AudioBufferList list = { .mNumberBuffers = 1, .mBuffers = {{2, frames * 4, pcm}} };
    UInt32 count = frames;
    OSStatus status = AudioConverterFillComplexBuffer(c->converter, supply, c, &count, &list, NULL);
    return status == noErr && count <= frames ? (int)count : -1;
}

void IPConvertClose(IPConverter *c) {
    if (c) {
        AudioConverterDispose(c->converter);
        free(c);
    }
}
