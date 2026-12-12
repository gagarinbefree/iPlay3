#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "AudioDeviceManager.h"
#import "LibraryController.h"

static UIColor *color(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                           blue:(rgb & 255)/255.0 alpha:1];
}

static NSString *kHz(double rate) {
    if (!(rate > 0)) return @"—";
    NSString *value = [NSString stringWithFormat:@"%.3f", rate/1000];
    while ([value hasSuffix:@"0"]) value = [value substringToIndex:value.length-1];
    if ([value hasSuffix:@"."]) value = [value substringToIndex:value.length-1];
    return [value stringByReplacingOccurrencesOfString:@"." withString:@","];
}

/** Landscape console for the active audio route, session measurements and stereo test. */
@interface OutputController : UIViewController <AVAudioPlayerDelegate>
- (void)activate;
- (void)deactivate;
@end

@implementation OutputController {
    UIImageView *_record;
    UILabel *_device, *_rate, *_status, *_port, *_date;
    UILabel *_actual[IPCount], *_format[IPCount], *_result[IPCount];
    UIButton *_button, *_rescan, *_library;
    AVAudioPlayer *_player;
    AudioDeviceManager *_manager;
    NSString *_route;
    BOOL _foreground, _interrupted, _active, _busy;
}

- (UILabel *)label:(NSString *)text frame:(CGRect)frame size:(CGFloat)size weight:(CGFloat)weight tint:(unsigned)tint {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color(tint);
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.55;
    [self.view addSubview:label];
    return label;
}

- (void)line:(CGRect)frame {
    UIView *rule = [[UIView alloc] initWithFrame:frame];
    rule.backgroundColor = color(0x30363d);
    [self.view addSubview:rule];
}

- (UIButton *)button:(CGRect)frame action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = frame;
    button.layer.cornerRadius = 10;
    button.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _manager = [AudioDeviceManager new];
    self.view.backgroundColor = color(0x11151a);
    [self line:CGRectMake(48, 91, 928, 1)];
    [self line:CGRectMake(48, 678, 928, 1)];
    [self line:CGRectMake(422, 125, 1, 520)];
    [self label:@"iPlay3" frame:CGRectMake(48, 19, 134, 53) size:33 weight:UIFontWeightBold tint:0xffb24b];
    [self label:@"ДИАГНОСТИКА ВЫХОДА" frame:CGRectMake(182, 30, 360, 36)
           size:15 weight:UIFontWeightSemibold tint:0xabb8c6];
    _library = [self button:CGRectMake(533, 22, 198, 48) action:@selector(openLibrary)];
    _library.backgroundColor = color(0xffb24b);
    [_library setTitleColor:color(0x151719) forState:UIControlStateNormal];
    [_library setTitle:@"Музыка по SMB" forState:UIControlStateNormal];
    _rescan = [self button:CGRectMake(746, 22, 230, 48) action:@selector(rescan)];
    _rescan.backgroundColor = color(0x252c34);
    [_rescan setTitleColor:color(0xffbd62) forState:UIControlStateNormal];
    [_rescan setTitleColor:color(0xa4aeb9) forState:UIControlStateDisabled];

    _record = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Record.png"]];
    _record.frame = CGRectMake(105, 120, 214, 214);
    [self.view addSubview:_record];
    _port = [self label:@"" frame:CGRectMake(36, 351, 352, 23) size:14 weight:UIFontWeightBold tint:0xffb24b];
    _device = [self label:@"" frame:CGRectMake(32, 379, 360, 46) size:28 weight:UIFontWeightSemibold tint:0xf5f4ef];
    _rate = [self label:@"—" frame:CGRectMake(36, 431, 352, 48) size:34 weight:UIFontWeightLight tint:0xf5f4ef];
    _button = [self button:CGRectMake(48, 510, 328, 58) action:@selector(toggle)];
    [_button setTitleColor:color(0x151719) forState:UIControlStateNormal];
    UILabel *tone = [self label:@"Левый → правый   /   440 Гц   /   2 с" frame:CGRectMake(30, 580, 364, 28)
                            size:16 weight:UIFontWeightRegular tint:0xc7d1dc];
    UILabel *hint = [self label:@"Сначала уменьшите громкость" frame:CGRectMake(30, 612, 364, 24)
                            size:15 weight:UIFontWeightRegular tint:0x9eacbb];
    for (UILabel *label in @[_port, _device, _rate, tone, hint]) label.textAlignment = NSTextAlignmentCenter;

    [self label:@"Частоты сессии iOS" frame:CGRectMake(466, 119, 510, 47)
           size:30 weight:UIFontWeightSemibold tint:0xf5f4ef];
    _date = [self label:@"" frame:CGRectMake(467, 169, 505, 26) size:15 weight:UIFontWeightRegular tint:0xaab7c4];
    NSArray *headers = @[@"Запрос, кГц", @"Факт, кГц", @"Совпадение", @"PCM 24"];
    CGFloat x[] = {468, 607, 731, 895};
    for (unsigned i = 0; i < 4; i++) {
        [self label:headers[i] frame:CGRectMake(x[i], 214, i == 3 ? 79 : 122, 25)
               size:15 weight:UIFontWeightSemibold tint:0xb6c2cf];
    }
    for (unsigned i = 0; i < IPCount; i++) {
        CGFloat y = 250 + 44*i;
        [self line:CGRectMake(467, y, 506, 1)];
        [self label:kHz(IPRates[i]) frame:CGRectMake(x[0], y, 120, 44)
               size:20 weight:UIFontWeightMedium tint:0xf4f5f6];
        _actual[i] = [self label:@"—" frame:CGRectMake(x[1], y, 116, 44) size:20 weight:UIFontWeightMedium tint:0xf4f5f6];
        _result[i] = [self label:@"—" frame:CGRectMake(x[2], y, 151, 44) size:17 weight:UIFontWeightMedium tint:0xb6c2cf];
        _format[i] = [self label:@"—" frame:CGRectMake(x[3], y, 81, 44) size:17 weight:UIFontWeightMedium tint:0xb6c2cf];
    }
    [self line:CGRectMake(467, 558, 506, 1)];
    UILabel *explanation = [self label:@"PCM 24 показывает, принял ли Core Audio 24-битный PCM от приложения. Разрядность сигнала на ЦАП неизвестна."
                                   frame:CGRectMake(467, 572, 508, 78) size:16 weight:UIFontWeightRegular tint:0xaab7c4];
    explanation.numberOfLines = 3;
    explanation.adjustsFontSizeToFitWidth = NO;
    _status = [self label:@"" frame:CGRectMake(48, 693, 716, 54) size:17 weight:UIFontWeightMedium tint:0xcdd6df];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *version = [NSString stringWithFormat:@"v%@  ·  %@", info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"]];
    UILabel *build = [self label:version frame:CGRectMake(777, 693, 199, 54) size:15 weight:UIFontWeightMedium tint:0xa3afbc];
    build.textAlignment = NSTextAlignmentRight;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
    [center addObserver:self selector:@selector(interrupted:) name:AVAudioSessionInterruptionNotification object:nil];
    [center addObserver:self selector:@selector(mediaReset:) name:AVAudioSessionMediaServicesWereResetNotification object:nil];
}

- (void)refresh {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    AVAudioSessionPortDescription *output = session.currentRoute.outputs.firstObject;
    _device.text = output.portName ?: @"Нет подключения";
    _port.text = output.portType.uppercaseString ?: @"АУДИОВЫХОД";
    _rate.text = !_busy && _active && session.sampleRate > 0
        ? [NSString stringWithFormat:@"%@ кГц", kHz(session.sampleRate)] : @"—";
    _button.enabled = !_busy && _active && output != nil && _foreground && !_interrupted;
    _button.backgroundColor = color(_button.enabled ? 0xffb24b : 0x818b94);
    [_button setTitle:_player ? @"Остановить" : @"Проверить стерео" forState:UIControlStateNormal];
    _library.enabled = !_busy && _foreground && !_interrupted;
    _rescan.enabled = _foreground && !_interrupted && !_busy;
    [_rescan setTitle:_busy ? @"Измерение…" : @"Проверить частоты" forState:UIControlStateNormal];
}

- (void)showRows:(NSArray<NSDictionary *> *)rows {
    for (unsigned i = 0; i < IPCount; i++) {
        NSDictionary *row = i < rows.count ? rows[i] : nil;
        BOOL match = [row[@"match"] boolValue];
        double actual = [row[@"actual"] doubleValue];
        _actual[i].text = kHz(actual);
        _result[i].text = !row ? @"—" : match ? @"Да" : !(actual > 0) ? @"Ошибка" :
                          [row[@"accepted"] boolValue] ? @"Нет" : @"Отклонено";
        _result[i].textColor = color(match ? 0x81dfbb : row ? 0xffbd62 : 0x758494);
        _format[i].text = !match ? @"—" : [row[@"pcm24"] boolValue] ? @"Да" : @"Нет";
        _format[i].textColor = color(match ? 0xe1e6ed : 0x758494);
    }
}

- (void)inspect:(BOOL)manual {
    if (!_foreground || _interrupted || self.presentedViewController) return;
    _busy = YES;
    _route = AudioDeviceManager.currentKey;
    [self stop];
    [self showRows:@[]];
    _date.text = @"Проверка без звука";
    _status.text = @"Определение аудиовыхода…";
    [_manager inspect:manual update:^(NSArray *rows, BOOL busy, BOOL active, NSString *status, NSDate *date) {
        self->_busy = busy;
        self->_active = active;
        self->_status.text = status;
        [self showRows:rows];
        if (!busy) {
            self->_route = AudioDeviceManager.currentKey;
            self->_date.text = date ? [@"Измерено  " stringByAppendingString:
                [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle]]
                : @"Нет сохранённого результата этой проверки";
            NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/iplay3-start.plist"];
            [@{@"version": NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"], @"date": NSDate.date,
               @"active": @(active), @"rate": @(AVAudioSession.sharedInstance.sampleRate), @"rows": rows,
               @"port": AVAudioSession.sharedInstance.currentRoute.outputs.firstObject.portType ?: @""}
                writeToFile:path atomically:YES];
        }
        [self refresh];
    }];
}

- (void)activate {
    _foreground = YES;
    _interrupted = NO;
    [self inspect:NO];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_foreground && !_busy) [self inspect:NO];
}

- (void)openLibrary {
    if (_busy) return;
    [self stop];
    LibraryController *browser = [LibraryController new];
    browser.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:browser animated:YES completion:nil];
}

- (void)rescan { [self inspect:YES]; }

- (void)mediaReset:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{ [self inspect:YES]; });
}

- (void)deactivate {
    _foreground = NO;
    _active = NO;
    [_manager suspend];
    [self stop];
}

- (void)stop {
    _player.delegate = nil;
    [_player stop];
    _player = nil;
    [_record.layer removeAnimationForKey:@"spin"];
    [self refresh];
}

/** Rate switches can themselves emit notifications. Ignore those on the same endpoint. */
- (void)routeChanged:(NSNotification *)note {
    NSUInteger reason = [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_foreground || self->_interrupted) return;
        NSString *key = AudioDeviceManager.currentKey;
        BOOL replaced = reason == AVAudioSessionRouteChangeReasonOldDeviceUnavailable ||
                        reason == AVAudioSessionRouteChangeReasonNewDeviceAvailable;
        if (replaced || (key && ![key isEqual:self->_route]) || (!key && !self->_busy && self->_route)) {
            [self inspect:replaced];
        } else if (!self->_busy) {
            [self refresh];
        }
    });
}

- (void)interrupted:(NSNotification *)note {
    NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (type == AVAudioSessionInterruptionTypeBegan) {
            self->_interrupted = YES;
            self->_active = NO;
            self->_status.text = @"Аудиосессия прервана";
            [self->_manager suspend];
            [self stop];
        } else if (self->_foreground) {
            [self activate];
        }
    });
}

/** Select a packaged stereo fixture close to the route rate. No sound plays at launch. */
- (void)toggle {
    if (_player) {
        [self stop];
        _status.text = @"Тест остановлен";
        return;
    }
    NSString *name = AVAudioSession.sharedInstance.sampleRate == 48000 ? @"check-48000" : @"check-44100";
    NSURL *url = [NSBundle.mainBundle URLForResource:name withExtension:@"wav"];
    NSError *error = nil;
    if (url) _player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&error];
    _player.delegate = self;
    if (![_player play]) {
        [self stop];
        _status.text = error.localizedDescription ?: @"Не удалось начать воспроизведение";
        return;
    }
    _status.text = @"Идёт проверка каналов";
    [self refresh];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.byValue = @(2 * M_PI);
        spin.duration = 2;
        [_record.layer addAnimation:spin forKey:@"spin"];
    }
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)ok {
    if (player != _player) return;
    [self stop];
    _status.text = ok ? @"Тест завершён" : @"Ошибка воспроизведения";
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player != _player) return;
    [self stop];
    _status.text = error.localizedDescription ?: @"Ошибка декодирования";
}
@end

/** Owns the foreground diagnostic console. */
@interface PlayerApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@property(nonatomic, strong) OutputController *console;
@end

@implementation PlayerApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.console = [OutputController new];
    self.window.rootViewController = self.console;
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)application {
    [self.console activate];
}
- (void)applicationWillResignActive:(UIApplication *)application {
    [self.console deactivate];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(PlayerApp.class));
    }
}
