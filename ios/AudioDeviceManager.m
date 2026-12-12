#import "AudioDeviceManager.h"
#import <AudioToolbox/AudioToolbox.h>

@interface AudioDeviceManager ()
@property(atomic) NSUInteger generation;
@end

/** Borrowed only by synchronous C callbacks on the device manager's serial queue. */
typedef struct {
    __unsafe_unretained AudioDeviceManager *owner;
    __unsafe_unretained AVAudioSession *session;
    __unsafe_unretained NSString *key;
    __unsafe_unretained NSMutableArray *rows;
    __unsafe_unretained IPScanUpdate callback;
    NSUInteger token;
    BOOL active;
    IPResult results[IPCount];
} Survey;

static bool current(void *context) {
    Survey *s = context;
    return s->owner.generation == s->token && [s->key isEqualToString:AudioDeviceManager.currentKey];
}

/** Even a rejected preference must be followed by activation before measuring the rate. */
static bool request(void *context, unsigned rate, double *actual) {
    Survey *s = context;
    AVAudioSession *session = s->session;
    if (s->active && ![session setActive:NO error:nil]) return false;
    BOOL accepted = [session setPreferredSampleRate:rate error:nil];
    s->active = [session setActive:YES error:nil];
    if (!s->active) return false;
    [NSThread sleepForTimeInterval:0.15];
    *actual = session.sampleRate;
    return accepted;
}

/** Probe packed signed 24-bit stereo on the app side of RemoteIO without starting playback.
 *  A client format is not evidence of the physical bit depth on USB.
 */
static bool accepts24(void *context, unsigned rate) {
    Survey *s = context;
    AudioComponentDescription desc = {kAudioUnitType_Output, kAudioUnitSubType_RemoteIO,
                                       kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    AudioUnit unit = NULL;
    if (!component || AudioComponentInstanceNew(component, &unit) != noErr || !unit) return false;
    AudioStreamBasicDescription format = {
        .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        .mBytesPerPacket = 6, .mFramesPerPacket = 1, .mBytesPerFrame = 6,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 24
    };
    bool match = false;
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                             0, &format, sizeof(format)) == noErr && AudioUnitInitialize(unit) == noErr) {
        AudioStreamBasicDescription readback = {0};
        UInt32 size = sizeof(readback);
        match = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                                     0, &readback, &size) == noErr &&
                readback.mFormatID == kAudioFormatLinearPCM && readback.mBitsPerChannel == 24 &&
                readback.mChannelsPerFrame == 2 && readback.mBytesPerFrame == 6 &&
                (readback.mFormatFlags & format.mFormatFlags) == format.mFormatFlags &&
                IPRateMatches(rate, readback.mSampleRate) && IPRateMatches(rate, s->session.sampleRate);
        AudioUnitUninitialize(unit);
    }
    AudioComponentInstanceDispose(unit);
    return match;
}

/** Copy immutable snapshots so the UI never observes the worker mutating its results. */
static void deliver(Survey *s, BOOL busy, NSString *message, NSDate *date) {
    NSArray *snapshot = [s->rows copy];
    IPScanUpdate callback = s->callback;
    AudioDeviceManager *owner = s->owner;
    NSUInteger token = s->token;
    BOOL active = s->active;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (token == owner.generation) callback(snapshot, busy, active, message, date);
    });
}

static void progress(void *context, unsigned count) {
    Survey *s = context;
    IPResult row = s->results[count-1];
    double rate = isfinite(row.actual) && row.actual > 0 ? row.actual : 0;
    [s->rows addObject:@{@"target": @(IPRates[count-1]), @"actual": @(rate),
                         @"accepted": @(row.requested), @"match": @(row.matched), @"pcm24": @(row.pcm24)}];
    NSString *status = count == IPCount ? @"Восстановление частоты…"
                        : [NSString stringWithFormat:@"Проверка частот · %u из %u", count, IPCount];
    deliver(s, YES, status, nil);
}

@implementation AudioDeviceManager {
    dispatch_queue_t _queue;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("io.github.gagarinbefree.iplay3.output", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

+ (NSString *)currentKey {
    AVAudioSessionPortDescription *port = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
    if (!port) return nil;
    return [NSString stringWithFormat:@"%@/%@/%@", port.portType, port.UID ?: @"", port.portName ?: @""];
}

- (void)suspend {
    self.generation++;
    dispatch_async(_queue, ^{
        [AVAudioSession.sharedInstance setActive:NO error:nil];
    });
}

- (void)inspect:(BOOL)manual update:(IPScanUpdate)update {
    NSUInteger token = ++self.generation;
    dispatch_async(_queue, ^{
        if (token != self.generation) return;
        AVAudioSession *session = AVAudioSession.sharedInstance;
        NSError *error = nil;
        BOOL ready = [session setCategory:AVAudioSessionCategoryPlayback error:&error] &&
                     [session setActive:YES error:&error];
        __attribute__((objc_precise_lifetime)) NSString *key = AudioDeviceManager.currentKey;
        __attribute__((objc_precise_lifetime)) NSMutableArray *rows = [NSMutableArray array];
        Survey survey = {self, session, key, rows, update, token, ready, {{0}}};
        if (!ready || !key.length || !(session.sampleRate > 0)) {
            deliver(&survey, NO, error.localizedDescription ?: @"Нет доступного аудиовыхода", nil);
            return;
        }
        unsigned baseline = (unsigned)(session.sampleRate + 0.5);
        NSString *os = NSProcessInfo.processInfo.operatingSystemVersionString;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *profile = [@"iPlay3.scan.v1/" stringByAppendingString:key];
        NSDictionary *saved = [defaults dictionaryForKey:profile];
        NSArray *previous = saved[@"rows"];
        BOOL identified = session.currentRoute.outputs.firstObject.UID.length > 0;
        BOOL same = identified && [saved[@"system"] isEqual:os] && [saved[@"route"] isEqual:key];
        if (IPUseCache((unsigned)previous.count, same, [saved[@"baseline"] unsignedIntValue] == baseline, manual)
            && current(&survey)) {
            [rows addObjectsFromArray:previous];
            deliver(&survey, NO, @"Сохранённые результаты", saved[@"date"]);
            return;
        }
        IPProbe probe = {&survey, current, request, accepts24, progress};
        IPScanStatus result = IPScan(probe, baseline, survey.results);
        if (result == IPCancelled || !current(&survey)) {
            // Do not apply a stale preference to a different route.
            if ([key isEqual:AudioDeviceManager.currentKey]) {
                [session setActive:NO error:nil];
                [session setPreferredSampleRate:baseline error:nil];
            }
            [rows removeAllObjects];
            deliver(&survey, NO, @"Аудиовыход изменился. Повторите проверку.", nil);
            return;
        }
        if (result != IPComplete) {
            deliver(&survey, NO, @"Не удалось вернуть исходную частоту", nil);
            return;
        }
        BOOL anyMatch = NO;
        for (NSDictionary *row in rows) anyMatch |= [row[@"match"] boolValue];
        if (!anyMatch) {
            deliver(&survey, NO, @"Нет подтверждённых частот. Повторите проверку.", nil);
            return;
        }
        NSDate *now = NSDate.date;
        if (identified) {
            [defaults setObject:@{@"baseline": @(baseline), @"system": os, @"route": key,
                                  @"date": now, @"rows": rows} forKey:profile];
        }
        deliver(&survey, NO, identified ? @"Проверка завершена" : @"Результат без сохранения · нет ID выхода", now);
    });
}
@end
