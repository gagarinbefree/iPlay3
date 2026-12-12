#import "StreamPlayer.h"
#import "AudioDeviceManager.h"
#include "Playback.h"
#include "Convert.h"
#include <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>

typedef struct {
    IPRing *ring;
    atomic_uint frames;
    atomic_bool cancelled;
    IPFile *file; // Accessed only on the SMB queue.
} IPTransport;

/** The real-time thread only pulls ready PCM. No Objective-C, allocation, locks or network I/O. */
static OSStatus render(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 count, AudioBufferList *data) {
    IPTransport *t = context;
    if (data->mNumberBuffers != 1 || !data->mBuffers[0].mData ||
        data->mBuffers[0].mDataByteSize / 4 < count) return kAudio_ParamError;
    unsigned got = IPRender(t->ring, data->mBuffers[0].mData, count);
    atomic_fetch_add_explicit(&t->frames, got, memory_order_relaxed);
    return noErr;
}

static int readSMB(void *context, uint8_t *buffer, unsigned capacity) {
    IPTransport *t = context;
    return atomic_load(&t->cancelled) ? -1 : IPReadFile(t->file, buffer, capacity);
}

@implementation StreamPlayer {
    IPTransport _transport;
    AudioUnit _output;
    unsigned _rate, _capacity;
    BOOL _running, _paused, _eof;
    NSString *_route, *_failure, *_lastMessage;
    NSTimer *_timer;
    void (^_update)(NSString *, BOOL);
}

- (void)dealloc {
    IPDestroyRing(_transport.ring);
}

- (BOOL)prepare {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    if (![audio setCategory:AVAudioSessionCategoryPlayback error:nil] ||
        ![audio setActive:YES error:nil]) return NO;
    _route = AudioDeviceManager.currentKey;
    if (!_route.length || !(audio.sampleRate >= 8000 && audio.sampleRate <= 384000)) return NO;
    _rate = (unsigned)(audio.sampleRate + 0.5);
    _capacity = _rate * 2;
    _transport.ring = IPCreateRing(_capacity);
    if (!_transport.ring) return NO;
    AudioComponentDescription desc = {kAudioUnitType_Output, kAudioUnitSubType_RemoteIO,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    if (!component || AudioComponentInstanceNew(component, &_output) != noErr || !_output) return NO;
    AudioStreamBasicDescription format = {
        .mSampleRate = _rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        .mBytesPerPacket = 4, .mFramesPerPacket = 1, .mBytesPerFrame = 4,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 16
    };
    AURenderCallbackStruct callback = { render, &_transport };
    return AudioUnitSetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                                 0, &format, sizeof format) == noErr &&
           AudioUnitSetProperty(_output, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                                 0, &callback, sizeof callback) == noErr &&
           AudioUnitInitialize(_output) == noErr && IPRateMatches(_rate, audio.sampleRate);
}

/** Record playback milestones locally, without filenames, network addresses or credentials. */
- (void)record:(NSString *)event {
    NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/iplay3-playback.plist"];
    [@{@"event":event, @"rate":@(_rate), @"frames":@(atomic_load(&_transport.frames)),
       @"date":NSDate.date, @"build":NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"]}
     writeToFile:file atomically:YES];
}

- (void)play:(NSString *)path session:(struct smb2_context *)session queue:(dispatch_queue_t)queue
      update:(void (^)(NSString *, BOOL))update {
    atomic_init(&_transport.cancelled, false);
    atomic_init(&_transport.frames, 0);
    _update = [update copy];
    if (![self prepare]) {
        [self finish:@"Не удалось открыть аудиовыход" event:@"output-error"];
        return;
    }
    _timer = [NSTimer timerWithTimeInterval:0.1 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self record:@"buffering"];
    dispatch_async(queue, ^{
        if (atomic_load(&self->_transport.cancelled)) return;
        NSString *failure = [self decode:path session:session];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (atomic_load(&self->_transport.cancelled)) return;
            self->_failure = failure;
            self->_eof = YES;
        });
    });
}

- (NSString *)decode:(NSString *)path session:(struct smb2_context *)session {
    IPTransport *t = &_transport;
    t->file = IPOpenFile(session, path.UTF8String);
    if (!t->file) return @"Не удалось открыть файл по SMB";
    IPDecoder *d = IPDecoderOpen(readSMB, t);
    IPConverter *converter = d ? IPConvertOpen(d, _rate) : NULL;
    NSString *error = nil;
    if (!d) error = @"Ошибка чтения FLAC или неподдерживаемые каналы";
    else if (!converter) error = @"Не удалось преобразовать формат PCM";
    int16_t samples[2*2048];
    while (converter && !atomic_load(&t->cancelled)) {
        if (_capacity - IPAvailable(t->ring) < 2048) {
            [NSThread sleepForTimeInterval:0.015];
            continue;
        }
        int frames = IPConvert(converter, samples, 2048);
        if (frames <= 0) {
            if (frames < 0) error = @"Ошибка чтения SMB или декодирования FLAC";
            break;
        }
        if (IPWrite(t->ring, samples, frames) != (unsigned)frames) {
            error = @"Ошибка буфера PCM";
            break;
        }
    }
    IPConvertClose(converter);
    IPDecoderClose(d);
    IPCloseFile(t->file);
    t->file = NULL;
    return error;
}

- (void)tick:(NSTimer *)timer {
    if (!_output) return;
    if (![_route isEqual:AudioDeviceManager.currentKey] ||
        !IPRateMatches(_rate, AVAudioSession.sharedInstance.sampleRate)) {
        [self finish:@"Аудиовыход изменился" event:@"route-changed"];
        return;
    }
    unsigned ready = IPAvailable(_transport.ring);
    IPPlaybackState state = IPState(_paused, _eof, _running, ready, _rate/3);
    if (state == IPEnded) {
        [self finish:_failure ?: @"Воспроизведение завершено" event:_failure ? @"error" : @"ended"];
        return;
    }
    if ((state == IPPlaying) != _running) {
        OSStatus result = _running ? AudioOutputUnitStop(_output) : AudioOutputUnitStart(_output);
        if (result != noErr) {
            [self finish:@"Ошибка запуска аудиовыхода" event:@"output-error"];
            return;
        }
        _running = !_running;
        [self record:_running ? @"playing" : _paused ? @"paused" : @"buffering"];
    }
    unsigned seconds = atomic_load(&_transport.frames)/_rate;
    NSString *mode = state == IPPaused ? @"Пауза" : state == IPPlaying ? @"Играет" : @"Загрузка";
    NSString *message = [NSString stringWithFormat:@"%@   %u:%02u\nPCM 16 бит   ·   %u Гц", mode, seconds/60, seconds%60, _rate];
    if (![_lastMessage isEqual:message]) {
        _lastMessage = message;
        _update(message, NO);
    }
}

- (void)setPaused:(BOOL)paused {
    _paused = paused;
    [self tick:_timer];
}

- (void)finish:(NSString *)message event:(NSString *)event {
    if (atomic_exchange(&_transport.cancelled, true)) return;
    [_timer invalidate];
    _timer = nil;
    if (_output) {
        AudioOutputUnitStop(_output);
        AudioUnitUninitialize(_output);
        AudioComponentInstanceDispose(_output);
        _output = NULL;
    }
    [self record:event];
    void (^callback)(NSString *, BOOL) = _update;
    _update = nil;
    if (callback) callback(message, YES);
}

- (void)stop { [self finish:@"Остановлено" event:@"stopped"]; }
@end
