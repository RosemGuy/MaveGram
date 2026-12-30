//
//  MGDemoTD.m — заглушка libtdjson с выдуманными чатами: для скриншотов и проверки интерфейса
//  без аккаунта и сети. Собирается и запускается через scripts/demo/run_demo.sh.
//  MG_DEMO_AUTH=1 — показать окно входа вместо списка чатов.
//

#import <Cocoa/Cocoa.h>

static NSMutableArray *gQueue;         // ответы и обновления, ждущие td_receive
static NSCondition *gCond;
static NSMutableDictionary *gHistory;  // chat id -> массив сообщений (старые -> новые)
static NSMutableDictionary *gChats;
static long long gNextId = 1000;
static int gNextFile = 1;
static int gNow;
static NSString *gDir;
static const long long kMe = 1;

// Язык демо-данных — как у интерфейса приложения
static NSString *D(NSString *ru, NSString *en) {
    return [[[[NSBundle mainBundle] preferredLocalizations] objectAtIndex:0] hasPrefix:@"ru"] ? ru : en;
}

static void push(NSDictionary *d) {
    [gCond lock]; [gQueue addObject:d]; [gCond signal]; [gCond unlock];
}

static NSDictionary *text(NSString *s, NSArray *entities) {
    return @{@"@type": @"formattedText", @"text": s, @"entities": entities ?: @[]};
}
static NSDictionary *entity(NSString *all, NSString *part, NSDictionary *type) {
    NSRange r = [all rangeOfString:part];
    return @{@"@type": @"textEntity", @"offset": @(r.location), @"length": @(r.length), @"type": type};
}
static NSDictionary *T(NSString *s) { return @{@"@type": @"messageText", @"text": text(s, nil)}; }

static NSDictionary *fileAt(NSString *path, long long size) {
    return @{@"@type": @"file", @"id": @(gNextFile++), @"size": @(size),
             @"local": @{@"@type": @"localFile", @"path": path ?: @"", @"is_downloading_completed": @(path != nil)}};
}

#pragma mark - Картинки (рисуем сами, чтобы не тащить чужие)

static NSString *savePicture(NSString *name, int w, int h, void (^draw)(void)) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    NSString *path = [gDir stringByAppendingPathComponent:name];
    [[rep representationUsingType:NSJPEGFileType properties:@{NSImageCompressionFactor: @0.9}] writeToFile:path atomically:YES];
    return path;
}

static NSColor *rgb(CGFloat r, CGFloat g, CGFloat b) { return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:1]; }

static void ridge(CGFloat w, CGFloat base, CGFloat amp, CGFloat phase, NSColor *c) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(0, 0)];
    for (int x = 0; x <= w; x += 4) {
        CGFloat t = x / w * 6.28 + phase;
        [p lineToPoint:NSMakePoint(x, base + amp * (sin(t) * 0.6 + sin(t * 2.3 + 1) * 0.3 + sin(t * 5.1) * 0.1))];
    }
    [p lineToPoint:NSMakePoint(w, 0)];
    [p closePath];
    [c setFill]; [p fill];
}

static NSString *landscape(NSString *name, int w, int h) {
    return savePicture(name, w, h, ^{
        NSGradient *sky = [[NSGradient alloc] initWithColorsAndLocations:rgb(0.99, 0.80, 0.52), 0.0,
                           rgb(0.95, 0.56, 0.50), 0.45, rgb(0.36, 0.38, 0.62), 1.0, nil];
        [sky drawInRect:NSMakeRect(0, 0, w, h) angle:90];
        [rgb(1, 0.94, 0.78) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(w * 0.64, h * 0.50, h * 0.16, h * 0.16)] fill];
        ridge(w, h * 0.46, h * 0.12, 0.4, rgb(0.55, 0.42, 0.56));
        ridge(w, h * 0.32, h * 0.11, 2.2, rgb(0.36, 0.30, 0.46));
        ridge(w, h * 0.16, h * 0.08, 4.0, rgb(0.17, 0.17, 0.28));
    });
}

#pragma mark - Данные

static NSDictionary *addUser(long long uid, NSString *first, NSString *last, NSString *username, NSDictionary *status, BOOL bot) {
    NSDictionary *u = @{@"@type": @"user", @"id": @(uid), @"first_name": first, @"last_name": last,
        @"phone_number": @"", @"usernames": @{@"active_usernames": username ? @[username] : @[]},
        @"type": @{@"@type": bot ? @"userTypeBot" : @"userTypeRegular"}, @"status": status ?: @{@"@type": @"userStatusRecently"}};
    push(@{@"@type": @"updateUser", @"user": u});
    return u;
}

static void say(long long chat, long long from, int minutesAgo, NSDictionary *content, NSDictionary *extra) {
    NSMutableArray *h = [gHistory objectForKey:@(chat)];
    if (!h) { h = [NSMutableArray array]; [gHistory setObject:h forKey:@(chat)]; }
    BOOL channel = from < 0;
    NSMutableDictionary *m = [@{@"@type": @"message", @"id": @(gNextId++), @"chat_id": @(chat),
        @"sender_id": channel ? @{@"@type": @"messageSenderChat", @"chat_id": @(from)}
                              : @{@"@type": @"messageSenderUser", @"user_id": @(from)},
        @"is_outgoing": @(from == kMe), @"date": @(gNow - minutesAgo * 60), @"content": content} mutableCopy];
    if (extra) [m addEntriesFromDictionary:extra];
    [h addObject:m];
}

static void addChat(long long cid, NSString *title, NSDictionary *type, int unread, BOOL muted, BOOL pinned, NSArray *folders) {
    NSDictionary *last = [[gHistory objectForKey:@(cid)] lastObject];
    // Порядок: закреплённые сверху, остальные по дате
    long long order = [[last objectForKey:@"date"] longLongValue] * 1000 + (pinned ? (1LL << 50) : 0);
    NSMutableArray *pos = [NSMutableArray arrayWithObject:@{@"list": @{@"@type": @"chatListMain"},
                                                           @"order": [NSString stringWithFormat:@"%lld", order], @"is_pinned": @(pinned)}];
    for (NSNumber *f in folders)
        [pos addObject:@{@"list": @{@"@type": @"chatListFolder", @"chat_folder_id": f},
                         @"order": [NSString stringWithFormat:@"%lld", order], @"is_pinned": @NO}];
    long long lastId = [[last objectForKey:@"id"] longLongValue];
    NSDictionary *c = @{@"@type": @"chat", @"id": @(cid), @"title": title, @"type": type, @"last_message": last,
        @"unread_count": @(unread), @"last_read_inbox_message_id": @(lastId - unread), @"last_read_outbox_message_id": @(lastId),
        @"positions": pos, @"permissions": @{@"can_send_basic_messages": @YES},
        @"notification_settings": @{@"use_default_mute_for": @NO, @"mute_for": @(muted ? 100000 : 0)}};
    [gChats setObject:c forKey:@(cid)];
    push(@{@"@type": @"updateNewChat", @"chat": c});
}

static NSDictionary *priv(long long uid) { return @{@"@type": @"chatTypePrivate", @"user_id": @(uid)}; }
static NSDictionary *super(long long sid, BOOL channel, NSString *username, int members) {
    push(@{@"@type": @"updateSupergroup", @"supergroup": @{@"id": @(sid), @"member_count": @(members),
        @"usernames": @{@"active_usernames": username ? @[username] : @[]}, @"status": @{@"@type": @"chatMemberStatusMember"}}});
    return @{@"@type": @"chatTypeSupergroup", @"supergroup_id": @(sid), @"is_channel": @(channel)};
}
static NSDictionary *replyTo(int back, long long chat) {
    NSArray *h = [gHistory objectForKey:@(chat)];
    NSDictionary *m = [h objectAtIndex:h.count - back];
    return @{@"reply_to": @{@"@type": @"messageReplyToMessage", @"chat_id": @(chat), @"message_id": [m objectForKey:@"id"]}};
}

static void buildData(void) {
    NSDictionary *online = @{@"@type": @"userStatusOnline", @"expires": @(gNow + 86400)};
    push(@{@"@type": @"updateOption", @"name": @"my_id", @"value": @{@"@type": @"optionValueInteger", @"value": @"1"}});
    push(@{@"@type": @"updateConnectionState", @"state": @{@"@type": @"connectionStateReady"}});
    push(@{@"@type": @"updateChatFolders", @"chat_folders": @[
        @{@"id": @1, @"title": D(@"Работа", @"Work")}, @{@"id": @2, @"title": D(@"Каналы", @"Channels")}, @{@"id": @3, @"title": D(@"Старые маки", @"Old Macs")}]});

    addUser(kMe, D(@"Демо", @"Demo"), @"", @"demo_user", online, NO);
    addUser(11, D(@"Алиса", @"Alice"), D(@"Примерова", @"Example"), @"alisa_example", online, NO);
    addUser(12, D(@"Борис", @"Boris"), D(@"Тестов", @"Testman"), @"boris_example", nil, NO);
    addUser(13, D(@"Вера", @"Vera"), D(@"Образцова", @"Sample"), @"vera_example", nil, NO);
    addUser(14, D(@"Глеб", @"Gleb"), D(@"Макетов", @"Mockup"), nil, @{@"@type": @"userStatusOffline", @"was_online": @(gNow - 1500)}, NO);
    addUser(15, D(@"Погодный бот", @"Weather Bot"), @"", @"weather_example_bot", nil, YES);

    // --- Личный чат: ответы, фото, голосовое, файл
    NSString *big = landscape(@"sunset.jpg", 1280, 800), *small = landscape(@"sunset-s.jpg", 640, 400);
    NSDictionary *photo = @{@"@type": @"messagePhoto", @"caption": text(D(@"Вид с перевала, вчера вечером", @"View from the pass, last night"), nil),
        @"photo": @{@"sizes": @[@{@"width": @640, @"height": @400, @"photo": fileAt(small, 90000)},
                                @{@"width": @1280, @"height": @800, @"photo": fileAt(big, 260000)}]}};
    uint8_t wave[63];
    for (int i = 0; i < 63; i++) wave[i] = (uint8_t)(128 + 120 * sin(i * 0.7) * sin(i * 0.13 + 0.4));
    NSString *wf = [[NSData dataWithBytes:wave length:63] base64EncodedStringWithOptions:0];
    say(11, 11, 1500, T(D(@"Привет! Ты дома?", @"Hi! Are you home?")), nil);
    say(11, kMe, 1496, T(D(@"Да, достал с полки старый MacBook", @"Yes, just took my old MacBook off the shelf")), nil);
    say(11, 11, 1490, T(D(@"Который белый? Он ещё живой?", @"The white one? Is it still alive?")), nil);
    say(11, kMe, 1488, T(D(@"Живее всех живых. 2 ГБ памяти и Mavericks 😊", @"Alive and well. 2 GB of RAM and Mavericks 😊")), nil);
    say(11, 11, 42, photo, nil);
    say(11, kMe, 40, T(D(@"Красота! Пришли потом в полном размере", @"Beautiful! Send me the full size later")), replyTo(1, 11));
    say(11, 11, 37, @{@"@type": @"messageVoiceNote", @"caption": text(@"", nil),
        @"voice_note": @{@"duration": @14, @"waveform": wf, @"voice": fileAt(nil, 48000)}}, nil);
    NSString *t = D(@"Собрал из исходников, всё завелось. Инструкция в README.md", @"Built it from source, it just works. Steps are in README.md");
    say(11, kMe, 6, @{@"@type": @"messageText", @"text": text(t, @[entity(t, @"README.md", @{@"@type": @"textEntityTypeCode"})])}, nil);
    say(11, 11, 4, T(D(@"Отлично, вечером попробую на своём", @"Great, I'll try it on mine tonight")), nil);

    // --- Группа
    NSDictionary *club = super(501, NO, @"old_macs_example", 128);
    say(-501, 13, 190, T(D(@"Кто-нибудь ставил SSD в iMac 2009 года?", @"Has anyone put an SSD in a 2009 iMac?")), nil);
    say(-501, 12, 186, T(D(@"Ставил, разница огромная. Главное — не потерять винты от экрана", @"I have, it's a huge difference. Just don't lose the display screws")), replyTo(1, -501));
    say(-501, 13, 185, T(D(@"А датчик температуры диска?", @"What about the drive temperature sensor?")), nil);
    say(-501, 12, 183, T(D(@"Приклеил старый на корпус, вентилятор не шумит", @"Taped the old one to the case, the fan stays quiet")), nil);
    say(-501, kMe, 60, T(D(@"У меня так же, третий год работает", @"Same here, third year running")), nil);
    say(-501, 14, 55, @{@"@type": @"messagePoll", @"poll": @{@"question": text(D(@"Какая система на вашем старом маке?", @"What does your old Mac run?"), nil),
        @"options": @[@{@"text": text(@"10.8 Mountain Lion", nil), @"vote_percentage": @23},
                      @{@"text": text(@"10.9 Mavericks", nil), @"vote_percentage": @61},
                      @{@"text": text(D(@"Другая", @"Other"), nil), @"vote_percentage": @16}]}}, nil);
    t = D(@"Проголосовала. Mavericks — лучшая!", @"Voted. Mavericks is the best!");
    say(-501, 13, 21, @{@"@type": @"messageText", @"text": text(t, @[entity(t, D(@"лучшая", @"the best"), @{@"@type": @"textEntityTypeBold"})])}, nil);
    say(-501, 12, 12, @{@"@type": @"messageDocument", @"caption": text(D(@"Схема разборки", @"Teardown diagram"), nil),
        @"document": @{@"file_name": @"iMac-2009.pdf", @"document": fileAt(nil, 2411724)}}, nil);

    // --- Канал
    NSDictionary *news = super(502, YES, @"demo_news_example", 5120);
    t = D(@"Демо-канал\nЗдесь бывают новости, ссылки на example.com и #хештеги.", @"Demo channel\nNews, links to example.com and #hashtags live here.");
    say(-502, -502, 300, @{@"@type": @"messageText", @"text": text(t, @[
        entity(t, D(@"Демо-канал", @"Demo channel"), @{@"@type": @"textEntityTypeBold"}),
        entity(t, @"example.com", @{@"@type": @"textEntityTypeUrl"}),
        entity(t, D(@"#хештеги", @"#hashtags"), @{@"@type": @"textEntityTypeHashtag"})])}, nil);

    say(12, 12, 95, T(D(@"Созвон переносим на 15:00", @"The call is moved to 15:00")), nil);
    say(12, kMe, 90, T(D(@"Хорошо, буду", @"OK, I'll be there")), nil);
    say(15, 15, 400, T(D(@"Завтра −3°, небольшой снег", @"Tomorrow −3°, light snow")), nil);
    say(14, 14, 2900, T(D(@"Спасибо, получил!", @"Got it, thanks!")), nil);
    say(kMe, kMe, 4400, T(D(@"Список покупок: термопаста, отвёртка T8", @"Shopping list: thermal paste, T8 screwdriver")), nil);
    NSDictionary *work = super(503, NO, nil, 9);
    say(-503, 13, 130, T(D(@"Макеты лежат в общей папке", @"The mockups are in the shared folder")), nil);

    addChat(11, D(@"Алиса Примерова", @"Alice Example"), priv(11), 0, NO, YES, nil);
    addChat(-501, D(@"Клуб старых маков", @"Old Mac Club"), club, 3, NO, NO, @[@3]);
    addChat(12, D(@"Борис Тестов", @"Boris Testman"), priv(12), 0, NO, NO, @[@1]);
    addChat(-503, D(@"Проект «Пример»", @"Project “Example”"), work, 1, NO, NO, @[@1]);
    addChat(-502, D(@"Демо-новости", @"Demo News"), news, 12, YES, NO, @[@2, @3]);
    addChat(15, D(@"Погодный бот", @"Weather Bot"), priv(15), 0, YES, NO, nil);
    addChat(14, D(@"Глеб Макетов", @"Gleb Mockup"), priv(14), 0, NO, NO, nil);
    addChat(kMe, D(@"Избранное", @"Saved Messages"), priv(kMe), 0, NO, NO, nil);
}

static void authState(NSString *t, NSDictionary *more) {
    NSMutableDictionary *s = [@{@"@type": t} mutableCopy];
    if (more) [s addEntriesFromDictionary:more];
    push(@{@"@type": @"updateAuthorizationState", @"authorization_state": s});
}

#pragma mark - Запросы

static NSDictionary *answer(NSDictionary *q) {
    NSString *t = [q objectForKey:@"@type"];
    long long chat = [[q objectForKey:@"chat_id"] longLongValue];
    if ([t isEqualToString:@"getOption"]) {
        authState(@"authorizationStateWaitTdlibParameters", nil);
        return @{@"@type": @"optionValueString", @"value": @"demo"};
    }
    if ([t isEqualToString:@"setTdlibParameters"]) {
        if (getenv("MG_DEMO_AUTH")) authState(@"authorizationStateWaitPhoneNumber", nil);
        else { buildData(); authState(@"authorizationStateReady", nil); }
    } else if ([t isEqualToString:@"close"] || [t isEqualToString:@"logOut"]) {
        authState(@"authorizationStateClosed", nil);
    } else if ([t isEqualToString:@"loadChats"]) {
        return @{@"@type": @"error", @"code": @404, @"message": @"Not Found"};   // всё уже отдано
    } else if ([t isEqualToString:@"getChatHistory"]) {
        long long from = [[q objectForKey:@"from_message_id"] longLongValue];
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *m in [[gHistory objectForKey:@(chat)] reverseObjectEnumerator])
            if (!from || [[m objectForKey:@"id"] longLongValue] < from) [out addObject:m];
        return @{@"@type": @"messages", @"total_count": @(out.count), @"messages": out};
    } else if ([t isEqualToString:@"getRepliedMessage"]) {
        for (NSDictionary *m in [gHistory objectForKey:@(chat)])
            if ([[m objectForKey:@"id"] isEqual:[q objectForKey:@"message_id"]]) {
                long long rid = [[[m objectForKey:@"reply_to"] objectForKey:@"message_id"] longLongValue];
                for (NSDictionary *r in [gHistory objectForKey:@(chat)])
                    if ([[r objectForKey:@"id"] longLongValue] == rid) return r;
            }
        return @{@"@type": @"error", @"code": @404, @"message": @"Not Found"};
    } else if ([t isEqualToString:@"getUserFullInfo"]) {
        return @{@"@type": @"userFullInfo", @"bio": text(D(@"Выдуманный собеседник для демо-режима", @"A made-up contact for demo mode"), nil)};
    } else if ([t isEqualToString:@"getSupergroupFullInfo"]) {
        return @{@"@type": @"supergroupFullInfo", @"description": D(@"Выдуманный чат для демо-режима", @"A made-up chat for demo mode")};
    } else if ([t isEqualToString:@"downloadFile"] || [t isEqualToString:@"sendMessage"]) {
        return @{@"@type": @"error", @"code": @400, @"message": D(@"Демо-режим", @"Demo mode")};
    } else if ([t isEqualToString:@"getStorageStatisticsFast"]) {
        return @{@"@type": @"storageStatisticsFast", @"files_size": @18874368, @"file_count": @42, @"database_size": @5242880};
    }
    return @{@"@type": @"ok"};
}

#pragma mark - Интерфейс tdjson

#define EXPORT __attribute__((visibility("default")))

EXPORT int td_create_client_id(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gQueue = [NSMutableArray new]; gCond = [NSCondition new];
        gHistory = [NSMutableDictionary new]; gChats = [NSMutableDictionary new];
        gDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mavegram-demo"];
        [[NSFileManager defaultManager] createDirectoryAtPath:gDir withIntermediateDirectories:YES attributes:nil error:NULL];
        gNow = (int)time(NULL);
    });
    return 1;
}

EXPORT void td_send(int client, const char *request) {
    @autoreleasepool {
        NSDictionary *q = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:request length:strlen(request)] options:0 error:NULL];
        NSMutableDictionary *r = [answer(q) mutableCopy];
        id extra = [q objectForKey:@"@extra"];
        if (extra) { [r setObject:extra forKey:@"@extra"]; push(r); }
    }
}

EXPORT const char *td_receive(double timeout) {
    static NSData *last;   // строка живёт до следующего вызова, как в TDLib
    @autoreleasepool {
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:timeout];
        NSDictionary *d = nil;
        [gCond lock];
        while (!gQueue.count && timeout > 0 && [gCond waitUntilDate:until]) {}
        if (gQueue.count) { d = [gQueue objectAtIndex:0]; [gQueue removeObjectAtIndex:0]; }
        [gCond unlock];
        if (!d) return NULL;
        NSMutableData *j = [[NSJSONSerialization dataWithJSONObject:d options:0 error:NULL] mutableCopy];
        [j appendBytes:"\0" length:1];
        last = j;
        return last.bytes;
    }
}

EXPORT const char *td_execute(const char *request) { return NULL; }
