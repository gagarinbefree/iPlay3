#import "LibraryController.h"
#include "MusicShare.h"
#include <string.h>

static UIColor *tint(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                           blue:(rgb & 255)/255.0 alpha:1];
}

/** Copy borrowed UTF-8 names on the worker queue. */
static void collect(void *data, const char *name, bool directory, uint64_t size) {
    NSString *text = [NSString stringWithUTF8String:name];
    if (text) [(__bridge NSMutableArray *)data addObject:@{@"name": text, @"folder": @(directory), @"size": @(size)}];
}

@interface LibraryController () <UITableViewDelegate, UITableViewDataSource, UITextFieldDelegate>
@end

@implementation LibraryController {
    UITextField *_address, *_login, *_password;
    UILabel *_status, *_path, *_count, *_track, *_detail;
    UITableView *_table;
    UIButton *_connect, *_up, *_refresh;
    NSArray *_items;
    NSString *_root, *_folder;
    dispatch_queue_t _worker;
    struct smb2_context *_session; // Only accessed on _worker until the last queued block releases self.
    BOOL _busy, _connected, _closed;
}

- (void)dealloc {
    IPDisconnect(_session);
}

- (UILabel *)label:(NSString *)text frame:(CGRect)frame size:(CGFloat)size color:(unsigned)color {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    label.textColor = tint(color);
    [self.view addSubview:label];
    return label;
}

- (UIButton *)button:(NSString *)text frame:(CGRect)frame action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.layer.cornerRadius = 9;
    b.backgroundColor = tint(0x252c34);
    [b setTitle:text forState:UIControlStateNormal];
    [b setTitleColor:tint(0xffbd62) forState:UIControlStateNormal];
    [b setTitleColor:tint(0x88939e) forState:UIControlStateDisabled];
    b.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (UITextField *)field:(NSString *)name hint:(NSString *)hint y:(CGFloat)y {
    [self label:name frame:CGRectMake(40, y, 326, 23) size:15 color:0xb8c3cf];
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectMake(40, y+26, 326, 46)];
    f.delegate = self;
    f.keyboardAppearance = UIKeyboardAppearanceDark;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.returnKeyType = UIReturnKeyNext;
    f.backgroundColor = tint(0x202730);
    f.layer.cornerRadius = 8;
    f.textColor = UIColor.whiteColor;
    f.tintColor = tint(0xffbd62);
    f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    f.leftViewMode = UITextFieldViewModeAlways;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.attributedPlaceholder = [[NSAttributedString alloc] initWithString:hint
        attributes:@{NSForegroundColorAttributeName: tint(0x9aa6b5)}];
    [self.view addSubview:f];
    return f;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _worker = dispatch_queue_create("io.github.gagarinbefree.iplay3.smb", DISPATCH_QUEUE_SERIAL);
    self.view.backgroundColor = tint(0x11151a);
    [self label:@"Музыка по SMB" frame:CGRectMake(40, 20, 330, 50) size:29 color:0xffb24b];
    [self button:@"‹  Аудиовыход" frame:CGRectMake(817, 22, 167, 46) action:@selector(close)];
    _address = [self field:@"Сервер и общая папка" hint:@"smb://server/Music" y:91];
    _login = [self field:@"Логин  ·  пусто для гостя" hint:@"Имя или ДОМЕН\\имя" y:178];
    _password = [self field:@"Пароль" hint:@"Не сохраняется" y:265];
    _password.secureTextEntry = YES;
    _password.returnKeyType = UIReturnKeyGo;
    // A local USB preset can prefill the form. It never initiates authentication.
    NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/iplay3-smb.plist"];
    NSDictionary *preset = [NSDictionary dictionaryWithContentsOfFile:file];
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:@"iPlay3.smb.address"];
    NSString *endpoint = [preset[@"address"] isKindOfClass:NSString.class] ? preset[@"address"] : nil;
    _address.text = saved.length ? saved : endpoint;
    if (endpoint.length && [_address.text isEqual:endpoint] && [preset[@"login"] isKindOfClass:NSString.class]) {
        _login.text = preset[@"login"];
        [_address addTarget:self action:@selector(clearPresetLogin) forControlEvents:UIControlEventEditingChanged];
    }
    _connect = [self button:@"Подключиться" frame:CGRectMake(40, 354, 326, 50) action:@selector(connect)];
    [_connect setTitleColor:tint(0x171b20) forState:UIControlStateNormal];
    _status = [self label:@"Введите адрес и нажмите «Подключиться»." frame:CGRectMake(40, 419, 326, 91)
                     size:17 color:0xdde3e9];
    _status.numberOfLines = 4;
    UILabel *hint = [self label:@"SMB 2 / 3   ·   только чтение\n\nВыберите FLAC, чтобы проверить частоту, разрядность и каналы. Воспроизведение пока недоступно."
                          frame:CGRectMake(40, 537, 320, 168) size:16 color:0xaab7c4];
    hint.numberOfLines = 7;
    _up = [self button:@"↑  Вверх" frame:CGRectMake(412, 22, 108, 46) action:@selector(up)];
    _refresh = [self button:@"Обновить" frame:CGRectMake(532, 22, 126, 46) action:@selector(refresh)];
    _path = [self label:@"Папки и FLAC" frame:CGRectMake(414, 91, 570, 34) size:22 color:0xf4f6f8];
    _path.lineBreakMode = NSLineBreakByTruncatingHead;
    _count = [self label:@"" frame:CGRectMake(414, 128, 570, 25) size:15 color:0xaab7c4];
    _table = [[UITableView alloc] initWithFrame:CGRectMake(412, 168, 572, 459) style:UITableViewStylePlain];
    _table.delegate = self;
    _table.dataSource = self;
    _table.rowHeight = 58;
    _table.backgroundColor = tint(0x181e25);
    _table.layer.cornerRadius = 10;
    _table.separatorColor = tint(0x303942);
    _table.tableFooterView = [UIView new];
    [self.view addSubview:_table];
    _track = [self label:@"" frame:CGRectMake(414, 649, 568, 30) size:19 color:0xf3f5f6];
    _detail = [self label:@"" frame:CGRectMake(414, 682, 568, 55) size:17 color:0xffbd62];
    _detail.numberOfLines = 2;
    [self setBusy:NO];
}

- (void)clearPresetLogin {
    _login.text = _password.text = @"";
    [_address removeTarget:self action:@selector(clearPresetLogin) forControlEvents:UIControlEventEditingChanged];
}

- (void)setBusy:(BOOL)busy {
    _busy = busy;
    _address.enabled = _login.enabled = _password.enabled = !busy && !_connected;
    _connect.enabled = !busy;
    _table.userInteractionEnabled = _refresh.enabled = !busy && _connected;
    _up.enabled = !busy && _connected && ![_folder isEqualToString:_root];
    _connect.backgroundColor = tint(busy ? 0x303942 : 0xffb24b);
    [_connect setTitle:busy ? @"Подождите…" : _connected ? @"Отключиться" : @"Подключиться"
              forState:UIControlStateNormal];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field == _password) [self connect];
    else [(field == _address ? _login : _password) becomeFirstResponder];
    return YES;
}

- (void)close {
    _closed = YES;
    _password.text = @"";
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)connect {
    if (_busy) return;
    [self.view endEditing:YES];
    if (_connected) {
        dispatch_async(_worker, ^{ IPDisconnect(self->_session); self->_session = NULL; });
        _connected = NO;
        _items = nil;
        _folder = _root = nil;
        [_table reloadData];
        _track.text = _detail.text = _count.text = @"";
        _path.text = @"Папки и FLAC";
        _status.text = @"Отключено";
        [self setBusy:NO];
        return;
    }
    NSCharacterSet *spaces = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *target = [_address.text stringByTrimmingCharactersInSet:spaces];
    NSMutableData *buffer = [[target dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [buffer appendBytes:"" length:1];
    IPAddress parsed;
    if (!target.length || strlen(buffer.bytes) != buffer.length-1 || !IPParse(buffer.mutableBytes, &parsed)) {
        _status.text = @"Введите адрес без пароля, например smb://server/Music";
        return;
    }
    _root = [NSString stringWithUTF8String:parsed.path];
    _folder = _root;
    NSString *login = [_login.text stringByTrimmingCharactersInSet:spaces];
    NSArray *parts = [login componentsSeparatedByString:@"\\"];
    if (parts.count > 2 || (login.length && ![parts.lastObject length])) {
        _status.text = @"Введите имя или ДОМЕН\\имя.";
        return;
    }
    NSString *user = login.length ? [parts.lastObject uppercaseString] : @"GUEST";
    NSString *domain = parts.count == 2 ? parts.firstObject : @"";
    NSString *password = _password.text ?: @"";
    _password.text = @"";
    [self setBusy:YES];
    _status.text = @"Подключение к серверу…";
    dispatch_async(_worker, ^{
        // The parsed UTF-8 fields borrow bytes from this captured data object.
        __attribute__((objc_precise_lifetime)) NSData *storage = buffer;
        (void)storage;
        self->_session = IPConnect(&parsed, user.UTF8String, domain.UTF8String, password.UTF8String);
        BOOL ok = self->_session != NULL;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_closed) return;
            if (!ok) {
                self->_status.text = @"Нет подключения. Проверьте сеть, адрес папки, логин и пароль.";
                [self setBusy:NO];
                return;
            }
            self->_connected = YES;
            [NSUserDefaults.standardUserDefaults setObject:target forKey:@"iPlay3.smb.address"];
            [self loadFolder:self->_root];
        });
    });
}

- (void)refresh { [self loadFolder:_folder]; }

- (void)up {
    if (![_folder isEqualToString:_root]) [self loadFolder:_folder.stringByDeletingLastPathComponent];
}

- (void)loadFolder:(NSString *)path {
    [self setBusy:YES];
    _status.text = @"Чтение папки…";
    _track.text = _detail.text = @"";
    dispatch_async(_worker, ^{
        NSMutableArray *rows = [NSMutableArray array];
        BOOL ok = IPList(self->_session, path.UTF8String, collect, (__bridge void *)rows);
        [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSComparisonResult byType = [b[@"folder"] compare:a[@"folder"]];
            return byType ?: [a[@"name"] localizedStandardCompare:b[@"name"]];
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_closed) return;
            if (ok) {
                self->_folder = path;
                self->_items = rows;
                self->_path.text = path.length ? path : @"Корень общей папки";
                self->_count.text = rows.count ? [NSString stringWithFormat:@"Папок и файлов: %lu", (unsigned long)rows.count]
                                              : @"Папок и FLAC здесь нет";
                self->_status.text = @"Подключено";
                [self->_table reloadData];
                self->_table.contentOffset = CGPointZero;
            } else {
                if (!self->_folder) self->_folder = self->_root;
                self->_status.text = @"Не удалось открыть папку. Проверьте путь и права доступа или подключитесь заново.";
            }
            [self setBusy:NO];
        });
    });
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _items.count;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"entry"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"entry"];
        cell.backgroundColor = tint(0x181e25);
        cell.selectedBackgroundView = [UIView new];
        cell.selectedBackgroundView.backgroundColor = tint(0x323d48);
        cell.detailTextLabel.textColor = tint(0xaab7c4);
        cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
    }
    NSDictionary *item = _items[index.row];
    BOOL directory = [item[@"folder"] boolValue];
    cell.textLabel.text = item[@"name"];
    cell.textLabel.textColor = tint(directory ? 0xffbd62 : 0xf0f3f7);
    cell.detailTextLabel.text = directory ? @"Папка" :
        [NSByteCountFormatter stringFromByteCount:[item[@"size"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
    cell.accessoryType = directory ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    if (_busy || !_connected) return;
    NSDictionary *item = _items[index.row];
    NSString *name = item[@"name"];
    NSString *path = _folder.length ? [NSString stringWithFormat:@"%@/%@", _folder, name] : name;
    if ([item[@"folder"] boolValue]) {
        [self loadFolder:path];
        return;
    }
    [self setBusy:YES];
    _track.text = name;
    _detail.text = @"Чтение заголовка FLAC…";
    dispatch_async(_worker, ^{
        IPStreamInfo info = {0};
        IPFileStatus result = IPInspect(self->_session, path.UTF8String, &info);
        NSString *message;
        if (result == IPReadable) {
            message = [NSString stringWithFormat:@"%u Гц   ·   %u бит   ·   %@", info.rate, info.bits,
                       info.channels == 1 ? @"Моно" : @"Стерео"];
        } else if (result == IPMultichannel) {
            message = @"Многоканальная запись. Поддерживаются только моно и стерео.";
        } else {
            message = result == IPInvalid ? @"Не найден стандартный заголовок FLAC."
                                          : @"Ошибка чтения. Проверьте доступ к файлу и соединение.";
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_closed) return;
            self->_detail.text = message;
            [self setBusy:NO];
        });
    });
}
@end
