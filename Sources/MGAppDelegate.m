//
//  MGAppDelegate.m — меню, переключение окон входа/основного, уведомления, корректное завершение.
//

#import "MGAppDelegate.h"
#import "MGTDClient.h"
#import "MGStore.h"
#import "MGUtil.h"
#import "MGTheme.h"
#import "MGAuthWindowController.h"
#import "MGMainWindowController.h"
#import "MGPrefsWindowController.h"

#ifndef MG_DEFAULT_API_ID
#define MG_DEFAULT_API_ID 0
#endif
#ifndef MG_DEFAULT_API_HASH
#define MG_DEFAULT_API_HASH ""
#endif

@implementation MGAppDelegate {
    MGAuthWindowController *_auth;
    MGMainWindowController *_main;
    MGPrefsWindowController *_prefs;
    BOOL _terminating;
    BOOL _replied;
}

#pragma mark - Launch

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{MGDefaultsNotify: @YES, MGDefaultsNotifySound: @YES,
                                                              MGDefaultsNotifyPreview: @YES}];
    [self buildMenu];

    // Ключи API можно «вшить» при сборке: make API_ID=… API_HASH=…
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (MG_DEFAULT_API_ID > 0 && strlen(MG_DEFAULT_API_HASH) > 0 && ![d integerForKey:MGDefaultsApiId]) {
        [d setInteger:MG_DEFAULT_API_ID forKey:MGDefaultsApiId];
        [d setObject:@MG_DEFAULT_API_HASH forKey:MGDefaultsApiHash];
    }

    NSString *err = nil;
    if (![[MGTDClient shared] loadLibrary:&err]) {
        NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Не удалось загрузить TDLib") defaultButton:MGL(@"Завершить") alternateButton:nil
                                       otherButton:nil informativeTextWithFormat:MGL(@"%@\n\nСоберите libtdjson.dylib скриптом scripts/build_tdlib.sh и положите её в MaveGram.app/Contents/Frameworks."), err];
        [a runModal];
        [NSApp terminate:nil];
        return;
    }

    [[NSUserNotificationCenter defaultUserNotificationCenter] setDelegate:self];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(authChanged:) name:MGAuthStateChangedNotification object:nil];
    [nc addObserver:self selector:@selector(newMessage:) name:MGNewMessageNotification object:nil];

    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"MGTestNotification"])
        [self performSelector:@selector(sendTestNotification:) withObject:nil afterDelay:3];

    _auth = [MGAuthWindowController new];
    [_auth showWindow:nil];
    [[MGStore shared] start];
}

- (void)authChanged:(NSNotification *)n {
    NSDictionary *state = [n.userInfo objectForKey:@"state"];
    NSString *t = MGType(state);
    if (_terminating) return;
    if ([t isEqualToString:@"authorizationStateReady"]) {
        [_auth.window orderOut:nil];
        if (!_main) _main = [MGMainWindowController new];
        [_main showWindow:nil];
        [self setOnline:[NSApp isActive]];
        return;
    }
    [_main.window orderOut:nil];
    if ([t isEqualToString:@"authorizationStateLoggingOut"] || [t isEqualToString:@"authorizationStateClosed"])
        [_main selectChat:0];
    [_auth updateForAuthState:state error:[n.userInfo objectForKey:@"error"]];
    if (![_auth.window isVisible]) [_auth showWindow:nil];
}

#pragma mark - Notifications

// Круглая картинка для баннера: скачанный аватар или цветной кружок с инициалами
static NSImage *MGNotificationImage(NSDictionary *photo, NSString *title, long long peerId) {
    MGStore *store = [MGStore shared];
    NSString *path = photo ? [store localPathForFile:photo] : nil;
    NSImage *src = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(64, 64)];
    [img lockFocus];
    [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
    MGDrawAvatar(NSMakeRect(0, 0, 64, 64), src, title, peerId);
    [img unlockFocus];
    return img;
}

- (void)newMessage:(NSNotification *)n {
    NSDictionary *m = [n.userInfo objectForKey:@"message"];
    if (MGBool(m, @"is_outgoing")) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (![d boolForKey:MGDefaultsNotify]) return;
    MGStore *store = [MGStore shared];
    if (![store.authStateType isEqualToString:@"authorizationStateReady"]) return;
    long long chatId = MGLong(m, @"chat_id");
    MGChat *chat = [store chatWithId:chatId];
    // В беззвучных чатах всё равно сообщаем об упоминаниях и ответах мне
    if (!chat || ([store isChatMuted:chat] && !MGBool(m, @"contains_unread_mention"))) return;
    // Старые сообщения, догруженные после офлайна, не показываем пачкой (время — по серверу)
    if ([store serverNow] - MGInt(m, @"date") > 120) return;
    BOOL chatVisible = [NSApp isActive] && store.openChatId == chatId && [_main.window isKeyWindow];
    if (chatVisible) return;

    NSDictionary *sender = MGDict(m, @"sender_id");
    BOOL senderIsChat = [MGType(sender) isEqualToString:@"messageSenderChat"];
    long long senderId = senderIsChat ? MGLong(sender, @"chat_id") : MGLong(sender, @"user_id");

    NSUserNotification *note = [NSUserNotification new];
    note.title = chat.title ?: @"MaveGram";
    if (chat.kind == MGChatKindGroup) note.subtitle = MGSenderName(sender);
    NSString *text = [d boolForKey:MGDefaultsNotifyPreview] ? MGContentSummary(MGDict(m, @"content")) : MGL(@"Новое сообщение");
    note.informativeText = text.length > 200 ? [text substringToIndex:200] : text;
    note.userInfo = @{@"chat_id": @(chatId), @"message_id": @(MGLong(m, @"id"))};
    if ([d boolForKey:MGDefaultsNotifySound]) note.soundName = NSUserNotificationDefaultSoundName;

    // 10.9+: аватар и ответ прямо из баннера
    if ([note respondsToSelector:@selector(setContentImage:)]) {
        BOOL useSender = chat.kind == MGChatKindGroup && senderId;
        NSDictionary *photo = useSender ? [store photoForSender:senderId isChat:senderIsChat] : chat.photoSmall;
        NSString *who = useSender ? (note.subtitle ?: chat.title) : chat.title;
        note.contentImage = MGNotificationImage(photo, who, useSender ? senderId : chatId);
        // Если аватар ещё не скачан — попросим TDLib, к следующему уведомлению будет
        if (photo && ![store localPathForFile:photo]) [store fetchFile:photo priority:2 completion:^(NSString *p) {}];
    }
    if ([note respondsToSelector:@selector(setHasReplyButton:)] && chat.kind != MGChatKindChannel) {
        note.hasReplyButton = YES;
        note.responsePlaceholder = MGL(@"Ответить…");
    }

    // Одно уведомление на чат: старое убираем
    NSUserNotificationCenter *center = [NSUserNotificationCenter defaultUserNotificationCenter];
    for (NSUserNotification *old in [center deliveredNotifications]) {
        if ([[old.userInfo objectForKey:@"chat_id"] longLongValue] == chatId) [center removeDeliveredNotification:old];
    }
    [center deliverNotification:note];
    if (![NSApp isActive]) [NSApp requestUserAttention:NSInformationalRequest];
}

// Пробное уведомление (кнопка в Настройках или запуск с -MGTestNotification YES)
- (void)sendTestNotification:(id)sender {
    NSUserNotification *note = [NSUserNotification new];
    note.title = @"MaveGram";
    note.subtitle = MGL(@"Проверка уведомлений");
    note.informativeText = MGL(@"Так будут выглядеть уведомления о новых сообщениях.");
    if ([[NSUserDefaults standardUserDefaults] boolForKey:MGDefaultsNotifySound]) note.soundName = NSUserNotificationDefaultSoundName;
    if ([note respondsToSelector:@selector(setContentImage:)])
        note.contentImage = MGNotificationImage(nil, @"Mave Gram", 7);
    [[NSUserNotificationCenter defaultUserNotificationCenter] deliverNotification:note];
}

// Показываем баннер и когда MaveGram на переднем плане (иначе OS X его глотает)
- (BOOL)userNotificationCenter:(NSUserNotificationCenter *)c shouldPresentNotification:(NSUserNotification *)note {
    return YES;
}

- (void)userNotificationCenter:(NSUserNotificationCenter *)c didActivateNotification:(NSUserNotification *)note {
    long long chatId = [[note.userInfo objectForKey:@"chat_id"] longLongValue];
    long long msgId = [[note.userInfo objectForKey:@"message_id"] longLongValue];
    [c removeDeliveredNotification:note];
    if ([note respondsToSelector:@selector(activationType)] &&
        note.activationType == NSUserNotificationActivationTypeReplied) {
        NSString *text = [note.response.string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length && chatId) {
            MGTDClient *td = [MGTDClient shared];
            if (msgId) [td send:@{@"@type": @"viewMessages", @"chat_id": @(chatId), @"message_ids": @[@(msgId)], @"force_read": @YES}];
            [td send:@{@"@type": @"sendMessage", @"chat_id": @(chatId),
                       @"input_message_content": @{@"@type": @"inputMessageText",
                                                   @"text": @{@"@type": @"formattedText", @"text": text}}}];
        }
        return;
    }
    [NSApp activateIgnoringOtherApps:YES];
    if (_main && chatId) {
        [_main showWindow:nil];
        [_main selectChat:chatId];
    }
}

#pragma mark - Activity

- (void)setOnline:(BOOL)online {
    if (![[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"]) return;
    [[MGTDClient shared] send:@{@"@type": @"setOption", @"name": @"online",
                                @"value": @{@"@type": @"optionValueBoolean", @"value": @(online)}}];
}

- (void)applicationDidBecomeActive:(NSNotification *)n {
    [self setOnline:YES];
    [[NSUserNotificationCenter defaultUserNotificationCenter] removeAllDeliveredNotifications];
}

- (void)applicationDidResignActive:(NSNotification *)n { [self setOnline:NO]; }

- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    if (!visible) [self showMainWindow:nil];
    return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return NO; }

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (_terminating) return NSTerminateLater;
    _terminating = YES;
    // Закрываем TDLib аккуратно, иначе база может остаться «грязной»
    [[MGStore shared] closeWithCompletion:^{ [self replyTerminate]; }];
    // Во время NSTerminateLater цикл крутится в modal-режиме — таймер нужен в common modes
    [self performSelector:@selector(replyTerminate) withObject:nil afterDelay:4.0 inModes:@[NSRunLoopCommonModes]];
    return NSTerminateLater;
}

- (void)replyTerminate {
    if (_replied) return;
    _replied = YES;
    [[MGTDClient shared] stop];
    [NSApp replyToApplicationShouldTerminate:YES];
}

#pragma mark - Actions

- (void)showPreferences:(id)sender {
    if (!_prefs) _prefs = [MGPrefsWindowController new];
    [_prefs showWindow:nil];
}

- (void)showMainWindow:(id)sender {
    if ([[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"] && _main) [_main showWindow:nil];
    else [_auth showWindow:nil];
}

- (void)findChat:(id)sender {
    [self showMainWindow:nil];
    [_main focusSearch];
}

- (void)logOutAccount:(id)sender {
    NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Выйти из аккаунта?") defaultButton:MGL(@"Выйти") alternateButton:MGL(@"Отмена")
                                   otherButton:nil informativeTextWithFormat:@"%@", MGL(@"Локальная база сообщений на этом Mac будет удалена.")];
    if ([a runModal] == NSAlertDefaultReturn) [[MGStore shared] logOut];
}

- (void)selectTheme:(NSMenuItem *)sender { MGThemeSetIndex(sender.tag); }

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(selectTheme:)) {
        item.state = (item.tag == MGThemeIndex()) ? NSOnState : NSOffState;
        return YES;
    }
    if (item.action == @selector(logOutAccount:) || item.action == @selector(findChat:))
        return [[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"];
    return YES;
}

#pragma mark - Menu

static NSMenuItem *MGItem(NSMenu *m, NSString *title, SEL action, NSString *key, NSUInteger mods) {
    NSMenuItem *it = [m addItemWithTitle:title action:action keyEquivalent:key];
    if (mods) it.keyEquivalentModifierMask = mods;
    return it;
}

- (void)buildMenu {
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@"MainMenu"];

    // Приложение
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"MaveGram"];
    MGItem(app, MGL(@"О программе MaveGram"), @selector(orderFrontStandardAboutPanel:), @"", 0);
    [app addItem:[NSMenuItem separatorItem]];
    MGItem(app, MGL(@"Настройки…"), @selector(showPreferences:), @",", 0).target = self;
    [app addItem:[NSMenuItem separatorItem]];
    NSMenuItem *services = MGItem(app, MGL(@"Службы"), nil, @"", 0);
    NSMenu *servicesMenu = [[NSMenu alloc] initWithTitle:MGL(@"Службы")];
    services.submenu = servicesMenu;
    [NSApp setServicesMenu:servicesMenu];
    [app addItem:[NSMenuItem separatorItem]];
    MGItem(app, MGL(@"Скрыть MaveGram"), @selector(hide:), @"h", 0);
    MGItem(app, MGL(@"Скрыть остальные"), @selector(hideOtherApplications:), @"h", NSCommandKeyMask | NSAlternateKeyMask);
    MGItem(app, MGL(@"Показать все"), @selector(unhideAllApplications:), @"", 0);
    [app addItem:[NSMenuItem separatorItem]];
    MGItem(app, MGL(@"Выйти из аккаунта…"), @selector(logOutAccount:), @"", 0).target = self;
    [app addItem:[NSMenuItem separatorItem]];
    MGItem(app, MGL(@"Завершить MaveGram"), @selector(terminate:), @"q", 0);
    [bar addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu = app;

    // Файл
    NSMenu *file = [[NSMenu alloc] initWithTitle:MGL(@"Файл")];
    MGItem(file, MGL(@"Закрыть окно"), @selector(performClose:), @"w", 0);
    [bar addItemWithTitle:MGL(@"Файл") action:nil keyEquivalent:@""].submenu = file;

    // Правка — без неё не работают ⌘C/⌘V в полях
    NSMenu *edit = [[NSMenu alloc] initWithTitle:MGL(@"Правка")];
    MGItem(edit, MGL(@"Отменить"), @selector(undo:), @"z", 0);
    MGItem(edit, MGL(@"Повторить"), @selector(redo:), @"Z", 0);
    [edit addItem:[NSMenuItem separatorItem]];
    MGItem(edit, MGL(@"Вырезать"), @selector(cut:), @"x", 0);
    MGItem(edit, MGL(@"Копировать"), @selector(copy:), @"c", 0);
    MGItem(edit, MGL(@"Вставить"), @selector(paste:), @"v", 0);
    MGItem(edit, MGL(@"Вставить без форматирования"), @selector(pasteAsPlainText:), @"V", NSCommandKeyMask | NSAlternateKeyMask);
    MGItem(edit, MGL(@"Удалить"), @selector(delete:), @"", 0);
    MGItem(edit, MGL(@"Выбрать все"), @selector(selectAll:), @"a", 0);
    [edit addItem:[NSMenuItem separatorItem]];
    MGItem(edit, MGL(@"Найти чат…"), @selector(findChat:), @"f", 0).target = self;
    [edit addItem:[NSMenuItem separatorItem]];
    MGItem(edit, MGL(@"Специальные символы…"), @selector(orderFrontCharacterPalette:), @" ", NSCommandKeyMask | NSControlKeyMask);
    [bar addItemWithTitle:MGL(@"Правка") action:nil keyEquivalent:@""].submenu = edit;

    // Вид
    NSMenu *view = [[NSMenu alloc] initWithTitle:MGL(@"Вид")];
    NSMenuItem *themes = MGItem(view, MGL(@"Оформление чата"), nil, @"", 0);
    NSMenu *themesMenu = [[NSMenu alloc] initWithTitle:MGL(@"Оформление чата")];
    NSArray *names = MGThemeNames();
    for (NSUInteger i = 0; i < names.count; i++) {
        NSMenuItem *it = MGItem(themesMenu, [names objectAtIndex:i], @selector(selectTheme:),
                                i < 9 ? [NSString stringWithFormat:@"%lu", (unsigned long)i + 1] : @"",
                                NSCommandKeyMask | NSAlternateKeyMask);
        it.target = self;
        it.tag = (NSInteger)i;
    }
    themes.submenu = themesMenu;
    [view addItem:[NSMenuItem separatorItem]];
    MGItem(view, MGL(@"Включить полноэкранный режим"), @selector(toggleFullScreen:), @"f", NSCommandKeyMask | NSControlKeyMask);
    [bar addItemWithTitle:MGL(@"Вид") action:nil keyEquivalent:@""].submenu = view;

    // Окно
    NSMenu *win = [[NSMenu alloc] initWithTitle:MGL(@"Окно")];
    MGItem(win, MGL(@"Свернуть"), @selector(performMiniaturize:), @"m", 0);
    MGItem(win, MGL(@"Изменить масштаб"), @selector(performZoom:), @"", 0);
    [win addItem:[NSMenuItem separatorItem]];
    MGItem(win, @"MaveGram", @selector(showMainWindow:), @"0", 0).target = self;
    [win addItem:[NSMenuItem separatorItem]];
    MGItem(win, MGL(@"Все окна — на передний план"), @selector(arrangeInFront:), @"", 0);
    [bar addItemWithTitle:MGL(@"Окно") action:nil keyEquivalent:@""].submenu = win;
    [NSApp setWindowsMenu:win];

    [NSApp setMainMenu:bar];
}

@end
