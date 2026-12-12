#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>

/** The initial landscape console reports the active route, never an inferred DAC model. */
@interface OutputController : UIViewController <AVAudioPlayerDelegate>
- (void)activate;
- (void)deactivate;
@end

static UIColor *color(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                           blue:(rgb & 255)/255.0 alpha:1];
}

@implementation OutputController {
    UIImageView *_record;
    UILabel *_device, *_rate, *_status, *_port;
    UIButton *_button;
    AVAudioPlayer *_player;
    BOOL _active;
}

/** Use the fixed landscape point grid shared by both iPad 3 display scales. */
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

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = color(0x11151a);
    for (int y = 98; y <= 670; y += 572) {
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(52, y, 920, 1)];
        line.backgroundColor = color(0x30363d);
        [self.view addSubview:line];
    }
    [self label:@"iPlay3" frame:CGRectMake(52, 21, 145, 54) size:34 weight:UIFontWeightBold tint:0xffb24b];
    UILabel *title = [self label:@"ПРОВЕРКА АУДИОВЫХОДА" frame:CGRectMake(570, 30, 402, 38)
                              size:14 weight:UIFontWeightSemibold tint:0xa3afbc];
    title.textAlignment = NSTextAlignmentRight;
    _record = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Record.png"]];
    _record.frame = CGRectMake(45, 157, 450, 450);
    [self.view addSubview:_record];

    _port = [self label:@"" frame:CGRectMake(544, 166, 428, 25) size:15 weight:UIFontWeightBold tint:0xffb24b];
    _device = [self label:@"" frame:CGRectMake(542, 199, 430, 68) size:40 weight:UIFontWeightSemibold tint:0xf5f4ef];
    [self label:@"Частота аудиосессии iOS" frame:CGRectMake(544, 290, 420, 28)
           size:18 weight:UIFontWeightRegular tint:0xa3afbc];
    _rate = [self label:@"—" frame:CGRectMake(541, 318, 431, 78) size:56 weight:UIFontWeightLight tint:0xf5f4ef];
    _button = [UIButton buttonWithType:UIButtonTypeSystem];
    _button.frame = CGRectMake(544, 436, 428, 68);
    _button.layer.cornerRadius = 12;
    _button.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightSemibold];
    [_button setTitleColor:color(0x151719) forState:UIControlStateNormal];
    [_button addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_button];
    [self label:@"Левый → правый     /     440 Гц     /     2 с" frame:CGRectMake(544, 514, 428, 36)
           size:17 weight:UIFontWeightRegular tint:0xd4d9df];
    [self label:@"Перед тестом уменьшите громкость." frame:CGRectMake(544, 551, 428, 34)
           size:17 weight:UIFontWeightRegular tint:0xa3afbc];
    _status = [self label:@"" frame:CGRectMake(52, 688, 700, 54) size:17 weight:UIFontWeightMedium tint:0xcdd6df];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *version = [NSString stringWithFormat:@"v%@  ·  %@", info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"]];
    UILabel *build = [self label:version frame:CGRectMake(774, 688, 198, 54)
                            size:15 weight:UIFontWeightMedium tint:0xa3afbc];
    build.textAlignment = NSTextAlignmentRight;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
    [center addObserver:self selector:@selector(interrupted:) name:AVAudioSessionInterruptionNotification object:nil];
}

- (void)refresh {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    AVAudioSessionPortDescription *output = session.currentRoute.outputs.firstObject;
    _device.text = output.portName ?: @"Нет подключения";
    _port.text = output.portType.uppercaseString ?: @"АУДИОВЫХОД";
    _rate.text = _active && session.sampleRate > 0
        ? [NSString stringWithFormat:@"%.0f Гц", session.sampleRate] : @"—";
    _button.enabled = _active && output != nil;
    _button.backgroundColor = color(_button.enabled ? 0xffb24b : 0x818b94);
    [_button setTitle:_player ? @"Остановить" : @"Проверить стерео" forState:UIControlStateNormal];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

/** Only record readiness after the foreground controller can read a real audio session. */
- (void)activate {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    NSError *error = nil;
    _active = [session setCategory:AVAudioSessionCategoryPlayback error:&error] &&
              [session setActive:YES error:&error];
    _status.text = _active ? @"Готово к проверке" : error.localizedDescription;
    [self refresh];
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/iplay3-start.plist"];
    [@{@"version": NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"],
       @"date": NSDate.date, @"active": @(_active), @"rate": @(session.sampleRate)}
        writeToFile:path atomically:YES];
}

- (void)stop {
    _player.delegate = nil;
    [_player stop];
    _player = nil;
    [_record.layer removeAnimationForKey:@"spin"];
    [self refresh];
}

- (void)deactivate {
    _active = NO;
    [self stop];
    [AVAudioSession.sharedInstance setActive:NO error:nil];
}

/** Notifications can arrive off the main queue. Never continue a tone on a new route. */
- (void)routeChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_player) self->_status.text = @"Выход изменился. Тест остановлен.";
        [self stop];
    });
}

- (void)interrupted:(NSNotification *)note {
    NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (type == AVAudioSessionInterruptionTypeBegan) {
            self->_active = NO;
            self->_status.text = @"Аудиосессия прервана";
            [self stop];
        } else if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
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
