//
//  MGPrefsWindowController.m — настройки в духе программ OS X 10.9 (Mail, Safari):
//  панель инструментов с вкладками-иконками, заголовок окна = название вкладки,
//  окно плавно меняет высоту под вкладку, форма «подпись справа : элемент слева».
//

#import "MGPrefsWindowController.h"
#import "MGStore.h"
#import "MGTDClient.h"
#import "MGImageCache.h"
#import "MGUtil.h"
#import "MGTheme.h"
#import "MGModels.h"
#import "MGCells.h"

static NSString *const kPaneGeneral = @"general";
static NSString *const kPaneNotify = @"notify";
static NSString *const kPaneNetwork = @"network";
static NSString *const kPaneAccount = @"account";
static NSString *const kLastPaneKey = @"PrefsLastPane";

static const CGFloat kWidth = 520;      // ширина всех вкладок одинаковая, как в Mail
static const CGFloat kLabelRight = 186; // правый край колонки подписей
static const CGFloat kControlX = 194;

#pragma mark - Аватар на вкладке «Учётная запись»

@interface MGPrefsAvatar : NSView
@property (nonatomic, strong) NSImage *image;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) long long peerId;
@end

@implementation MGPrefsAvatar
- (void)drawRect:(NSRect)r { MGDrawGlossyAvatar(NSInsetRect(self.bounds, 2, 2), self.image, self.name, self.peerId); }
@end

#pragma mark - Построитель формы

static NSTextField *MGStaticText(NSString *s, NSFont *f, NSColor *c, NSTextAlignment a) {
    NSTextField *l = [[NSTextField alloc] initWithFrame:NSZeroRect];
    l.bezeled = NO; l.drawsBackground = NO; l.editable = NO; l.selectable = NO;
    l.stringValue = s ?: @"";
    l.font = f; l.alignment = a;
    if (c) l.textColor = c;
    [[l cell] setWraps:YES];
    return l;
}

// Собирает вкладку сверху вниз: подпись в левой колонке, элемент справа
@interface MGForm : NSObject
- (void)gap:(CGFloat)h;
- (NSTextField *)row:(NSString *)label control:(NSView *)c;
- (void)note:(NSString *)text;
- (void)separator;
- (NSView *)finish;
@end

@implementation MGForm {
    NSMutableArray *_items;   // @[view, @(y от верха)]
    CGFloat _y;
}

- (id)init {
    if ((self = [super init])) { _items = [NSMutableArray array]; _y = 20; }
    return self;
}

- (void)gap:(CGFloat)h { _y += h; }

- (NSTextField *)row:(NSString *)label control:(NSView *)c {
    NSRect cf = c.frame;
    NSTextField *l = nil;
    if (label.length) {
        l = MGStaticText(label, [NSFont systemFontOfSize:13], nil, NSRightTextAlignment);
        // Подпись — на базовой линии первой строки элемента
        CGFloat off = 0;
        if ([c isKindOfClass:[NSPopUpButton class]]) off = 4;
        else if ([c isKindOfClass:[NSButton class]] && [(NSButton *)c bezelStyle] == NSRoundedBezelStyle) off = 7;
        else if ([c isKindOfClass:[NSTextField class]] && [(NSTextField *)c isEditable]) off = 2;
        l.frame = NSMakeRect(0, 0, kLabelRight, 17);
        [_items addObject:@[l, @(_y + off)]];
    }
    if (cf.origin.x <= 0) cf.origin.x = kControlX;
    c.frame = cf;
    [_items addObject:@[c, @(_y)]];
    _y += MAX(cf.size.height, 18) + 8;
    return l;
}

- (void)note:(NSString *)text {
    NSFont *font = [NSFont systemFontOfSize:11];
    CGFloat w = kWidth - kControlX - 40;
    NSRect br = [text boundingRectWithSize:NSMakeSize(w - 6, 400) options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: font}];
    NSTextField *n = MGStaticText(text, font, [NSColor colorWithCalibratedWhite:0.45 alpha:1], NSLeftTextAlignment);
    n.frame = NSMakeRect(kControlX + 18, 0, w, ceil(br.size.height) + 3);
    _y -= 4;
    [_items addObject:@[n, @(_y)]];
    _y += n.frame.size.height + 10;
}

- (void)separator {
    NSBox *b = [[NSBox alloc] initWithFrame:NSMakeRect(20, 0, kWidth - 40, 1)];
    b.boxType = NSBoxSeparator;
    _y += 4;
    [_items addObject:@[b, @(_y)]];
    _y += 15;
}

- (NSView *)finish {
    CGFloat height = _y + 12;
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, height)];
    for (NSArray *it in _items) {
        NSView *c = it[0];
        NSRect f = c.frame;
        f.origin.y = height - [it[1] doubleValue] - f.size.height;
        c.frame = f;
        [v addSubview:c];
    }
    return v;
}

@end

#pragma mark - Окно

@interface MGPrefsWindowController () <NSToolbarDelegate>
@end

@implementation MGPrefsWindowController {
    NSDictionary *_panes;        // id → NSView
    NSString *_current;
    // Основные
    NSPopUpButton *_theme;
    NSTextField *_storageInfo;
    // Уведомления
    NSButton *_notify, *_sound, *_preview;
    // Сеть
    NSPopUpButton *_type;
    NSTextField *_server, *_port, *_user, *_pass;
    NSTextField *_passLabel, *_userLabel;
    // Учётная запись
    MGPrefsAvatar *_avatar;
    NSTextField *_accName, *_accPhone, *_accUser;
    NSButton *_logout;
}

- (id)init {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, 200)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                backing:NSBackingStoreBuffered defer:YES];
    if ((self = [super initWithWindow:w])) {
        w.showsToolbarButton = NO;
        _panes = @{kPaneGeneral: [self buildGeneral], kPaneNotify: [self buildNotify],
                   kPaneNetwork: [self buildNetwork], kPaneAccount: [self buildAccount]};
        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"MGPrefsToolbar"];
        tb.delegate = self;
        tb.displayMode = NSToolbarDisplayModeIconAndLabel;
        tb.sizeMode = NSToolbarSizeModeRegular;
        tb.allowsUserCustomization = NO;
        w.toolbar = tb;
        NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:kLastPaneKey];
        [self selectPane:[_panes objectForKey:last] ? last : kPaneGeneral animate:NO];
        [self load];
        [w center];
    }
    return self;
}

#pragma mark Toolbar

- (NSArray *)paneIds { return @[kPaneGeneral, kPaneNotify, kPaneNetwork, kPaneAccount]; }
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)t { return [self paneIds]; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t { return [self paneIds]; }
- (NSArray *)toolbarSelectableItemIdentifiers:(NSToolbar *)t { return [self paneIds]; }

static NSString *MGPaneTitle(NSString *pid) {
    return [@{kPaneGeneral: MGL(@"Основные"), kPaneNotify: MGL(@"Уведомления"), kPaneNetwork: MGL(@"Сеть"),
              kPaneAccount: MGL(@"Учётная запись")} objectForKey:pid];
}

// Иконки — те же, что у соответствующих панелей Системных настроек
static NSImage *MGPaneIcon(NSString *pid) {
    NSString *pane = [@{kPaneNotify: @"Notifications", kPaneNetwork: @"Network", kPaneAccount: @"Accounts"} objectForKey:pid];
    if (pane) {
        NSString *path = [NSString stringWithFormat:@"/System/Library/PreferencePanes/%@.prefPane", pane];
        // Берём иконку панели из её ресурсов (iconForFile даёт общий значок файла, если Info.plist без CFBundleIconFile)
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSImage *img = [bundle imageForResource:pane];
        if (!img) {
            NSString *icon = [bundle objectForInfoDictionaryKey:@"CFBundleIconFile"];
            if (icon) img = [bundle imageForResource:[icon stringByDeletingPathExtension]];
        }
        if (!img && bundle) img = [[NSWorkspace sharedWorkspace] iconForFile:path];
        if (img) return img;
    }
    if ([pid isEqualToString:kPaneNetwork]) return [NSImage imageNamed:NSImageNameNetwork];
    if ([pid isEqualToString:kPaneAccount]) return [NSImage imageNamed:NSImageNameUser];
    return [NSImage imageNamed:NSImageNamePreferencesGeneral];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)pid willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *it = [[NSToolbarItem alloc] initWithItemIdentifier:pid];
    it.label = MGPaneTitle(pid);
    it.image = MGPaneIcon(pid);
    it.target = self;
    it.action = @selector(paneClicked:);
    return it;
}

- (void)paneClicked:(NSToolbarItem *)it { [self selectPane:it.itemIdentifier animate:YES]; }

- (void)selectPane:(NSString *)pid animate:(BOOL)animate {
    NSView *v = [_panes objectForKey:pid];
    if (!v) return;
    NSWindow *w = self.window;
    [w.toolbar setSelectedItemIdentifier:pid];
    w.title = MGPaneTitle(pid);
    if ([pid isEqualToString:_current]) return;
    _current = pid;
    [[NSUserDefaults standardUserDefaults] setObject:pid forKey:kLastPaneKey];
    if ([pid isEqualToString:kPaneGeneral]) [self refreshStorage];
    if ([pid isEqualToString:kPaneAccount]) [self refreshAccount];

    // Как в системных программах: старая вкладка убирается, окно меняет высоту (верх на месте), появляется новая
    NSRect content = [w contentRectForFrameRect:w.frame];
    CGFloat dy = v.frame.size.height - content.size.height;
    NSRect frame = w.frame;
    frame.origin.y -= dy;
    frame.size.height += dy;
    w.contentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, content.size.height)];
    [w setFrame:frame display:YES animate:animate && w.isVisible];
    w.contentView = v;
    [w recalculateKeyViewLoop];
}

#pragma mark Вкладки

static NSButton *MGCheck(NSString *title, id target, SEL action) {
    NSButton *b = [[NSButton alloc] initWithFrame:NSZeroRect];
    [b setButtonType:NSSwitchButton];
    b.title = title;
    b.target = target; b.action = action;
    [b sizeToFit];
    return b;
}

static NSButton *MGPushButton(NSString *title, id target, SEL action) {
    NSButton *b = [[NSButton alloc] initWithFrame:NSZeroRect];
    b.bezelStyle = NSRoundedBezelStyle;
    b.title = title;
    b.target = target; b.action = action;
    [b sizeToFit];
    NSRect f = b.frame;
    f.size.width = MAX(f.size.width + 12, 96);
    f.origin.x = kControlX - 6;   // рамка кнопки шире её видимой части
    b.frame = f;
    return b;
}

static NSPopUpButton *MGPopup(NSArray *titles, CGFloat width, id target, SEL action) {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(kControlX - 3, 0, width, 26) pullsDown:NO];
    [p addItemsWithTitles:titles];
    p.target = target; p.action = action;
    return p;
}

static NSTextField *MGField(CGFloat width, NSString *placeholder) {
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width, 22)];
    if (placeholder) [[f cell] setPlaceholderString:placeholder];
    return f;
}

- (NSView *)buildGeneral {
    MGForm *f = [MGForm new];
    _theme = MGPopup(MGThemeNames(), 180, self, @selector(themeChanged:));
    [f row:MGL(@"Оформление чата:") control:_theme];
    [f note:MGL(@"Меняет фон переписки и цвет пузырей. Окна и списки остаются стандартными.")];
    [f separator];
    _storageInfo = MGStaticText(@"", [NSFont systemFontOfSize:13], nil, NSLeftTextAlignment);
    _storageInfo.frame = NSMakeRect(0, 0, kWidth - kControlX - 20, 34);
    [f row:MGL(@"Хранилище:") control:_storageInfo];
    [f row:nil control:MGPushButton(MGL(@"Очистить кэш медиа"), self, @selector(clearCache:))];
    [f note:MGL(@"Загруженные фото, видео и голосовые удаляются с диска и при необходимости скачиваются заново.")];
    return [f finish];
}

- (NSView *)buildNotify {
    MGForm *f = [MGForm new];
    _notify = MGCheck(MGL(@"Показывать уведомления о новых сообщениях"), self, @selector(notifyChanged:));
    [f row:MGL(@"Уведомления:") control:_notify];
    _preview = MGCheck(MGL(@"Показывать текст сообщения"), self, @selector(notifyChanged:));
    [f row:nil control:_preview];
    _sound = MGCheck(MGL(@"Воспроизводить звук"), self, @selector(notifyChanged:));
    [f row:nil control:_sound];
    [f note:MGL(@"Стиль и расположение баннеров задаются в Системных настройках, в разделе «Уведомления».")];
    NSButton *test = MGPushButton(MGL(@"Проверить"), nil, @selector(sendTestNotification:));   // ловит делегат приложения
    NSButton *sys = MGPushButton(MGL(@"Системные настройки…"), self, @selector(openSystemNotifications:));
    NSRect r = sys.frame; r.origin.x = NSMaxX(test.frame) - 2; sys.frame = r;
    [f row:nil control:test];
    [f gap:-(test.frame.size.height + 8)];   // вторая кнопка — в той же строке
    [f row:nil control:sys];
    return [f finish];
}

- (NSView *)buildNetwork {
    MGForm *f = [MGForm new];
    _type = MGPopup(@[MGL(@"Без прокси"), @"SOCKS5", @"MTProto", @"HTTP"], 160, self, @selector(typeChanged:));
    [f row:MGL(@"Прокси:") control:_type];
    _server = MGField(190, MGL(@"адрес"));
    [f row:MGL(@"Сервер:") control:_server];
    _port = MGField(70, MGL(@"порт"));
    NSRect pr = _port.frame; pr.origin.x = kControlX + 198; _port.frame = pr;
    [f gap:-(22 + 8)];
    [f row:nil control:_port];
    _user = MGField(268, nil);
    _userLabel = [f row:MGL(@"Пользователь:") control:_user];
    _pass = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 268, 22)];
    _passLabel = [f row:MGL(@"Пароль:") control:_pass];
    [f note:MGL(@"Нужен, только если Telegram заблокирован в вашей сети. Для MTProto в поле «Secret» вставьте ключ из ссылки прокси.")];
    [f row:nil control:MGPushButton(MGL(@"Применить"), self, @selector(applyProxy:))];
    return [f finish];
}

- (NSView *)buildAccount {
    MGForm *f = [MGForm new];
    // Шапка: аватар и имя, как в «Пользователях и группах»
    NSView *head = [[NSView alloc] initWithFrame:NSMakeRect(kControlX - 76, 0, kWidth - kControlX + 56, 64)];
    _avatar = [[MGPrefsAvatar alloc] initWithFrame:NSMakeRect(0, 0, 64, 64)];
    [head addSubview:_avatar];
    _accName = MGStaticText(@"", [NSFont boldSystemFontOfSize:15], nil, NSLeftTextAlignment);
    _accName.frame = NSMakeRect(76, 32, head.frame.size.width - 80, 20);
    [head addSubview:_accName];
    _accPhone = MGStaticText(@"", [NSFont systemFontOfSize:12], [NSColor colorWithCalibratedWhite:0.4 alpha:1], NSLeftTextAlignment);
    _accPhone.frame = NSMakeRect(76, 12, head.frame.size.width - 80, 17);
    [head addSubview:_accPhone];
    [f row:nil control:head];
    [f gap:6];
    _accUser = MGStaticText(@"", [NSFont systemFontOfSize:13], nil, NSLeftTextAlignment);
    _accUser.frame = NSMakeRect(0, 0, kWidth - kControlX - 20, 17);
    _accUser.selectable = YES;
    [f row:MGL(@"Имя пользователя:") control:_accUser];
    [f separator];
    _logout = MGPushButton(MGL(@"Выйти…"), self, @selector(logOut:));
    [f row:MGL(@"Сеанс:") control:_logout];
    [f note:MGL(@"При выходе локальная база сообщений на этом Mac будет удалена.")];
    NSString *ver = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"";
    NSTextField *about = MGStaticText([NSString stringWithFormat:MGL(@"MaveGram %@ — неофициальный клиент Telegram"), ver],
                                      [NSFont systemFontOfSize:11], [NSColor colorWithCalibratedWhite:0.5 alpha:1], NSCenterTextAlignment);
    about.frame = NSMakeRect(20, 0, kWidth - 40, 16);
    [f gap:6];
    [f row:nil control:about];
    return [f finish];
}

#pragma mark Данные

- (void)showWindow:(id)sender {
    [self load];
    [self refreshAccount];
    [self refreshStorage];
    [super showWindow:sender];
}

- (void)load {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    _notify.state = [d boolForKey:MGDefaultsNotify] ? NSOnState : NSOffState;
    _sound.state = [d boolForKey:MGDefaultsNotifySound] ? NSOnState : NSOffState;
    _preview.state = [d boolForKey:MGDefaultsNotifyPreview] ? NSOnState : NSOffState;
    [self updateNotifyEnabled];
    [_theme selectItemAtIndex:MGThemeIndex()];
    [_type selectItemAtIndex:MIN(3, MAX(0, [d integerForKey:MGDefaultsProxyType]))];
    _server.stringValue = [d stringForKey:MGDefaultsProxyServer] ?: @"";
    NSInteger port = [d integerForKey:MGDefaultsProxyPort];
    _port.stringValue = port > 0 ? [NSString stringWithFormat:@"%ld", (long)port] : @"";
    _user.stringValue = [d stringForKey:MGDefaultsProxyUser] ?: @"";
    _pass.stringValue = [d stringForKey:MGDefaultsProxyPass] ?: @"";
    [self typeChanged:nil];
}

- (void)updateNotifyEnabled {
    BOOL on = _notify.state == NSOnState;
    [_sound setEnabled:on];
    [_preview setEnabled:on];
}

- (void)notifyChanged:(id)sender {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:_notify.state == NSOnState forKey:MGDefaultsNotify];
    [d setBool:_sound.state == NSOnState forKey:MGDefaultsNotifySound];
    [d setBool:_preview.state == NSOnState forKey:MGDefaultsNotifyPreview];
    [self updateNotifyEnabled];
}

- (void)openSystemNotifications:(id)sender {
    [[NSWorkspace sharedWorkspace] openFile:@"/System/Library/PreferencePanes/Notifications.prefPane"];
}

- (void)themeChanged:(id)sender { MGThemeSetIndex(_theme.indexOfSelectedItem); }

- (void)refreshAccount {
    MGStore *store = [MGStore shared];
    BOOL ready = [store.authStateType isEqualToString:@"authorizationStateReady"];
    _logout.enabled = ready;
    MGUser *me = ready && store.myUserId ? [store userWithId:store.myUserId] : nil;
    _accName.stringValue = me.fullName ?: (ready ? @"" : MGL(@"Вход не выполнен"));
    _accPhone.stringValue = me.phone.length ? [@"+" stringByAppendingString:me.phone] : @"";
    _accUser.stringValue = me.username.length ? [@"@" stringByAppendingString:me.username] : MGL(@"не задано");
    _avatar.name = me.fullName ?: @"?";
    _avatar.peerId = me ? store.myUserId : 0;
    [_avatar setNeedsDisplay:YES];
    if (me.photoSmall && !_avatar.image) {
        [store fetchFile:me.photoSmall priority:4 completion:^(NSString *p) {
            [[MGImageCache shared] loadImageAtPath:p pointSize:64 completion:^(NSImage *img) {
                self->_avatar.image = img;
                [self->_avatar setNeedsDisplay:YES];
            }];
        }];
    }
}

- (void)typeChanged:(id)sender {
    NSInteger t = _type.indexOfSelectedItem;
    BOOL on = t != 0;
    _server.enabled = on; _port.enabled = on;
    _user.enabled = on && t != 2;
    _userLabel.textColor = (on && t != 2) ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
    _pass.enabled = on;
    _passLabel.textColor = on ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
    _passLabel.stringValue = (t == 2) ? @"Secret:" : MGL(@"Пароль:");
}

- (void)applyProxy:(id)sender {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setInteger:_type.indexOfSelectedItem forKey:MGDefaultsProxyType];
    [d setObject:[_server.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] forKey:MGDefaultsProxyServer];
    [d setInteger:[_port.stringValue integerValue] forKey:MGDefaultsProxyPort];
    [d setObject:_user.stringValue forKey:MGDefaultsProxyUser];
    [d setObject:[_pass.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] forKey:MGDefaultsProxyPass];
    [d synchronize];
    // Прокси можно применить только после setTdlibParameters; иначе применится при старте
    NSString *st = [MGStore shared].authStateType;
    if (st && ![st isEqualToString:@"authorizationStateWaitTdlibParameters"]) [[MGStore shared] applyProxySettings];
}

- (void)refreshStorage {
    unsigned long long mem = MGPhysicalMemory();
    NSString *mode = MGIsLowMemoryMac() ? MGL(@"экономный режим") : MGL(@"обычный режим");
    _storageInfo.stringValue = [NSString stringWithFormat:MGL(@"ОЗУ %@, %@"), MGFormatBytes((long long)mem), mode];
    if (![[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"]) return;
    [[MGTDClient shared] send:@{@"@type": @"getStorageStatisticsFast"} handler:^(NSDictionary *r) {
        if (MGIsError(r)) return;
        self->_storageInfo.stringValue = [NSString stringWithFormat:MGL(@"Файлы: %@ (%d шт.), база: %@\nОЗУ %@, %@"),
            MGFormatBytes(MGLong(r, @"files_size")), MGInt(r, @"file_count"),
            MGFormatBytes(MGLong(r, @"database_size")), MGFormatBytes((long long)mem), mode];
    }];
}

- (void)clearCache:(id)sender {
    [[MGImageCache shared] removeAll];
    if (![[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"]) return;
    [[MGTDClient shared] send:@{@"@type": @"optimizeStorage", @"size": @0, @"ttl": @0, @"count": @0,
                                @"immunity_delay": @0, @"file_types": @[], @"chat_ids": @[], @"exclude_chat_ids": @[],
                                @"return_deleted_file_statistics": @NO, @"chat_limit": @0}
                      handler:^(NSDictionary *r) { [self refreshStorage]; }];
}

- (void)logOut:(id)sender {
    NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Выйти из учётной записи?") defaultButton:MGL(@"Выйти") alternateButton:MGL(@"Отмена")
                                   otherButton:nil informativeTextWithFormat:@"%@", MGL(@"Локальная база сообщений на этом Mac будет удалена.")];
    [a beginSheetModalForWindow:self.window modalDelegate:self didEndSelector:@selector(logoutAlertDidEnd:code:context:)
                    contextInfo:NULL];
}

- (void)logoutAlertDidEnd:(NSAlert *)a code:(NSInteger)code context:(void *)ctx {
    if (code != NSAlertDefaultReturn) return;
    [self.window orderOut:nil];
    [[MGStore shared] logOut];
}

@end
