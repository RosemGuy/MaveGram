//
//  MGModels.m
//

#import "MGModels.h"
#import "MGUtil.h"
#import "MGStore.h"
#import "MGTheme.h"
#import "MGImageCache.h"
#import "MGMedia.h"

#pragma mark - User

@implementation MGUser

- (NSString *)fullName {
    NSString *f = self.firstName ?: @"", *l = self.lastName ?: @"";
    NSString *n = l.length ? [NSString stringWithFormat:@"%@ %@", f, l] : f;
    if (!n.length) n = self.username.length ? self.username : MGL(@"Удалённый аккаунт");
    return n;
}

- (void)updateFromJSON:(NSDictionary *)u {
    self.userId = MGLong(u, @"id");
    self.firstName = MGStr(u, @"first_name");
    self.lastName = MGStr(u, @"last_name");
    self.phone = MGStr(u, @"phone_number");
    self.username = MGFirst(MGArray(MGDict(u, @"usernames"), @"active_usernames"));
    self.isBot = [MGType(MGDict(u, @"type")) isEqualToString:@"userTypeBot"];
    self.photoSmall = MGDict(MGDict(u, @"profile_photo"), @"small");
    [self updateStatusFromJSON:MGDict(u, @"status")];
}

- (void)updateStatusFromJSON:(NSDictionary *)s {
    self.statusType = MGType(s);
    self.wasOnline = MGInt(s, @"was_online");
    self.onlineExpires = MGInt(s, @"expires");
}

- (NSString *)statusText {
    if (self.isBot) return MGL(@"бот");
    NSString *t = self.statusType;
    int now = (int)[[NSDate date] timeIntervalSince1970];
    if ([t isEqualToString:@"userStatusOnline"] && self.onlineExpires > now) return MGL(@"в сети");
    if ([t isEqualToString:@"userStatusOnline"] || [t isEqualToString:@"userStatusOffline"]) {
        int w = [t isEqualToString:@"userStatusOffline"] ? self.wasOnline : self.onlineExpires;
        if (w <= 0) return MGL(@"был(а) недавно");
        if (now - w < 60) return MGL(@"был(а) только что");
        if (now - w < 3600) return [NSString stringWithFormat:MGL(@"был(а) %d мин. назад"), (now - w) / 60];
        if (MGSameDay(w, now)) return [NSString stringWithFormat:MGL(@"был(а) в %@"), MGFormatTime(w)];
        NSString *day = MGFormatDay(w);
        if ([day isEqualToString:MGL(@"Вчера")]) day = [day lowercaseString];   // название месяца не трогаем: «December 3»
        return [NSString stringWithFormat:MGL(@"был(а) %@ в %@"), day, MGFormatTime(w)];
    }
    if ([t isEqualToString:@"userStatusRecently"]) return MGL(@"был(а) недавно");
    if ([t isEqualToString:@"userStatusLastWeek"]) return MGL(@"был(а) на этой неделе");
    if ([t isEqualToString:@"userStatusLastMonth"]) return MGL(@"был(а) в этом месяце");
    return MGL(@"был(а) давно");
}

@end

#pragma mark - Chat

@implementation MGChat
@end

#pragma mark - Helpers

NSString *MGSenderName(NSDictionary *sender) {
    MGStore *store = [MGStore shared];
    if ([MGType(sender) isEqualToString:@"messageSenderUser"]) {
        MGUser *u = [store userWithId:MGLong(sender, @"user_id")];
        return u ? u.fullName : @"…";
    }
    MGChat *c = [store chatWithId:MGLong(sender, @"chat_id")];
    return c.title ?: @"…";
}

static NSString *MGUserName(long long uid) {
    MGUser *u = [[MGStore shared] userWithId:uid];
    return u ? u.fullName : MGL(@"пользователь");
}

static NSString *MGTextOf(NSDictionary *formatted) {
    return MGStr(formatted, @"text") ?: @"";
}

static NSString *MGWithCaption(NSString *label, NSDictionary *content) {
    NSString *cap = MGTextOf(MGDict(content, @"caption"));
    return cap.length ? [NSString stringWithFormat:@"%@, %@", label, cap] : label;
}

NSDictionary *MGStickerImageFile(NSDictionary *st) {
    if (!st || ![MGImageCache canDecodeWebP]) return nil;
    NSString *fmt = MGType(MGDict(st, @"format"));
    NSDictionary *th = MGDict(st, @"thumbnail");
    NSString *tf = MGType(MGDict(th, @"format"));
    BOOL staticThumb = [tf isEqualToString:@"thumbnailFormatWebp"] || [tf isEqualToString:@"thumbnailFormatJpeg"]
                    || [tf isEqualToString:@"thumbnailFormatPng"];
    // Обычный стикер — сам файл (512 px, чётче); анимированный — его статичная миниатюра
    if ([fmt isEqualToString:@"stickerFormatWebp"]) return MGDict(st, @"sticker");
    return staticThumb ? MGDict(th, @"file") : nil;
}

NSString *MGContentSummary(NSDictionary *c) {
    NSString *t = MGType(c);
    if ([t isEqualToString:@"messageText"]) return MGTextOf(MGDict(c, @"text"));
    if ([t isEqualToString:@"messagePhoto"]) return MGWithCaption(MGL(@"🖼 Фото"), c);
    if ([t isEqualToString:@"messageVideo"]) return MGWithCaption(MGL(@"📹 Видео"), c);
    if ([t isEqualToString:@"messageAnimation"]) return MGWithCaption(@"GIF", c);
    if ([t isEqualToString:@"messageVoiceNote"]) return MGL(@"🎤 Голосовое сообщение");
    if ([t isEqualToString:@"messageVideoNote"]) return MGL(@"⏺ Видеосообщение");
    if ([t isEqualToString:@"messageAudio"]) {
        NSDictionary *a = MGDict(c, @"audio");
        NSString *title = MGStr(a, @"title");
        return [NSString stringWithFormat:@"🎵 %@", title.length ? title : (MGStr(a, @"file_name") ?: MGL(@"Аудио"))];
    }
    if ([t isEqualToString:@"messageDocument"]) {
        NSString *name = MGStr(MGDict(c, @"document"), @"file_name");
        return MGWithCaption([NSString stringWithFormat:@"📎 %@", name.length ? name : MGL(@"Файл")], c);
    }
    if ([t isEqualToString:@"messageSticker"]) {
        NSString *e = MGStr(MGDict(c, @"sticker"), @"emoji");
        return [NSString stringWithFormat:MGL(@"%@ Стикер"), e.length ? e : @""];
    }
    if ([t isEqualToString:@"messageAnimatedEmoji"]) return MGStr(c, @"emoji") ?: @"";
    if ([t isEqualToString:@"messageContact"]) return MGL(@"👤 Контакт");
    if ([t isEqualToString:@"messageLocation"] || [t isEqualToString:@"messageVenue"]) return MGL(@"📍 Геопозиция");
    if ([t isEqualToString:@"messagePoll"]) return [NSString stringWithFormat:@"📊 %@", MGTextOf(MGDict(MGDict(c, @"poll"), @"question"))];
    if ([t isEqualToString:@"messageCall"]) return MGBool(c, @"is_video") ? MGL(@"📹 Видеозвонок") : MGL(@"📞 Звонок");
    if ([t isEqualToString:@"messageDice"]) return MGStr(c, @"emoji") ?: @"🎲";
    if ([t isEqualToString:@"messageGame"]) return MGL(@"🎮 Игра");
    if ([t isEqualToString:@"messagePinMessage"]) return MGL(@"📌 закрепил(а) сообщение");
    if ([t isEqualToString:@"messageChatAddMembers"]) return MGL(@"добавил(а) участников");
    if ([t isEqualToString:@"messageChatJoinByLink"]) return MGL(@"вступил(а) в группу");
    if ([t isEqualToString:@"messageChatDeleteMember"]) return MGL(@"покинул(а) группу");
    if ([t isEqualToString:@"messageChatChangeTitle"]) return MGL(@"изменил(а) название группы");
    if ([t isEqualToString:@"messageChatChangePhoto"]) return MGL(@"изменил(а) фото группы");
    if ([t isEqualToString:@"messageContactRegistered"]) return MGL(@"теперь в Telegram");
    if ([t isEqualToString:@"messageUnsupported"]) return MGL(@"Сообщение не поддерживается");
    return MGL(@"Сообщение");
}

NSAttributedString *MGAttributedFormattedText(NSDictionary *ft, NSFont *font, NSColor *color) {
    NSString *text = MGStr(ft, @"text") ?: @"";
    // Цвет не задаём: роль «body» перекрашивается под текущую тему при отрисовке
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:text
        attributes:@{NSFontAttributeName: font, MGTextRoleAttribute: @"body"}];
    NSUInteger len = text.length;
    NSFontManager *fm = [NSFontManager sharedFontManager];
    for (NSDictionary *e in MGArray(ft, @"entities")) {
        // offset/length в UTF-16 — так же, как индексы NSString
        NSUInteger off = (NSUInteger)MGInt(e, @"offset"), l = (NSUInteger)MGInt(e, @"length");
        if (off >= len || l == 0) continue;
        if (off + l > len) l = len - off;
        NSRange r = NSMakeRange(off, l);
        NSDictionary *type = MGDict(e, @"type");
        NSString *tt = MGType(type);
        if ([tt isEqualToString:@"textEntityTypeBold"]) {
            [s addAttribute:NSFontAttributeName value:[fm convertFont:font toHaveTrait:NSBoldFontMask] range:r];
        } else if ([tt isEqualToString:@"textEntityTypeItalic"]) {
            [s addAttribute:NSFontAttributeName value:[fm convertFont:font toHaveTrait:NSItalicFontMask] range:r];
        } else if ([tt isEqualToString:@"textEntityTypeCode"] || [tt isEqualToString:@"textEntityTypePre"] ||
                   [tt isEqualToString:@"textEntityTypePreCode"]) {
            [s addAttribute:NSFontAttributeName value:[NSFont fontWithName:@"Menlo" size:font.pointSize - 1] ?: font range:r];
        } else if ([tt isEqualToString:@"textEntityTypeStrikethrough"]) {
            [s addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:r];
        } else if ([tt isEqualToString:@"textEntityTypeUnderline"]) {
            [s addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:r];
        } else if ([tt isEqualToString:@"textEntityTypeUrl"]) {
            NSString *u = [text substringWithRange:r];
            if ([u rangeOfString:@"://"].location == NSNotFound) u = [@"http://" stringByAppendingString:u];
            NSURL *url = [NSURL URLWithString:u];
            if (url) [s addAttribute:NSLinkAttributeName value:url range:r];
        } else if ([tt isEqualToString:@"textEntityTypeTextUrl"]) {
            NSURL *url = [NSURL URLWithString:MGStr(type, @"url") ?: @""];
            if (url) [s addAttribute:NSLinkAttributeName value:url range:r];
        } else if ([tt isEqualToString:@"textEntityTypeEmailAddress"]) {
            NSURL *url = [NSURL URLWithString:[@"mailto:" stringByAppendingString:[text substringWithRange:r]]];
            if (url) [s addAttribute:NSLinkAttributeName value:url range:r];
        } else if ([tt isEqualToString:@"textEntityTypeMention"]) {
            // @username — ссылка, по клику открывается чат с ним
            NSString *name = [[text substringWithRange:r] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"@"]];
            NSURL *url = name.length ? [NSURL URLWithString:[@"mgmention:" stringByAppendingString:
                                         [name stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]]] : nil;
            if (url) [s addAttribute:NSLinkAttributeName value:url range:r];
            else [s addAttribute:MGTextRoleAttribute value:@"accent" range:r];
        } else if ([tt isEqualToString:@"textEntityTypeMentionName"]) {
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"mguser:%lld", MGLong(type, @"user_id")]];
            if (url) [s addAttribute:NSLinkAttributeName value:url range:r];
        } else if ([tt isEqualToString:@"textEntityTypeHashtag"] || [tt isEqualToString:@"textEntityTypeBotCommand"]) {
            [s addAttribute:MGTextRoleAttribute value:@"accent" range:r];
        }
    }
    return s;
}

#pragma mark - Message

@implementation MGMessage

static NSFont *MGBodyFont(void) { return [NSFont systemFontOfSize:13]; }

- (id)initWithJSON:(NSDictionary *)m {
    if ((self = [super init])) {
        self.messageId = MGLong(m, @"id");
        self.chatId = MGLong(m, @"chat_id");
        NSDictionary *sender = MGDict(m, @"sender_id");
        self.senderIsChat = [MGType(sender) isEqualToString:@"messageSenderChat"];
        self.senderId = self.senderIsChat ? MGLong(sender, @"chat_id") : MGLong(sender, @"user_id");
        self.outgoing = MGBool(m, @"is_outgoing");
        self.date = MGInt(m, @"date");
        self.editDate = MGInt(m, @"edit_date");
        NSString *ss = MGType(MGDict(m, @"sending_state"));
        self.pending = [ss isEqualToString:@"messageSendingStatePending"];
        self.failed = [ss isEqualToString:@"messageSendingStateFailed"];

        NSDictionary *fwd = MGDict(m, @"forward_info");
        if (fwd) {
            NSDictionary *o = MGDict(fwd, @"origin");
            NSString *ot = MGType(o);
            if ([ot isEqualToString:@"messageOriginUser"]) self.forwardFrom = MGUserName(MGLong(o, @"sender_user_id"));
            else if ([ot isEqualToString:@"messageOriginHiddenUser"]) self.forwardFrom = MGStr(o, @"sender_name");
            else if ([ot isEqualToString:@"messageOriginChat"]) self.forwardFrom = [[MGStore shared] chatWithId:MGLong(o, @"sender_chat_id")].title;
            else if ([ot isEqualToString:@"messageOriginChannel"]) self.forwardFrom = [[MGStore shared] chatWithId:MGLong(o, @"chat_id")].title;
            if (!self.forwardFrom) self.forwardFrom = @"…";
        }
        NSDictionary *reply = MGDict(m, @"reply_to");
        if ([MGType(reply) isEqualToString:@"messageReplyToMessage"]) {
            self.replyToMessageId = MGLong(reply, @"message_id");
            self.replyInChatId = MGLong(reply, @"chat_id") ?: self.chatId;
            // Цитата или содержимое (для ответов на сообщения из других чатов) приходят сразу
            NSString *quote = MGTextOf(MGDict(MGDict(reply, @"quote"), @"text"));
            NSDictionary *content = MGDict(reply, @"content");
            if (quote.length) self.replyPreview = quote;
            else if (content) self.replyPreview = MGContentSummary(content);
            NSDictionary *origin = MGDict(reply, @"origin");
            if (origin) {
                NSString *ot = MGType(origin);
                if ([ot isEqualToString:@"messageOriginUser"]) self.replyName = MGUserName(MGLong(origin, @"sender_user_id"));
                else if ([ot isEqualToString:@"messageOriginHiddenUser"]) self.replyName = MGStr(origin, @"sender_name");
                else if ([ot isEqualToString:@"messageOriginChat"]) self.replyName = [[MGStore shared] chatWithId:MGLong(origin, @"sender_chat_id")].title;
                else if ([ot isEqualToString:@"messageOriginChannel"]) self.replyName = [[MGStore shared] chatWithId:MGLong(origin, @"chat_id")].title;
                if (!self.replyPreview) self.replyName = nil;   // без текста всё равно догружаем
            }
        }
        [self applyContent:MGDict(m, @"content")];
    }
    return self;
}

- (void)invalidateLayout {
    self.layoutWidth = 0;
}

// Выбираем размер фото: самый маленький, который не хуже нужного (экономим память и трафик)
static NSDictionary *MGPickPhotoSize(NSArray *sizes, int wantPixels) {
    NSDictionary *best = nil, *largest = nil;
    for (NSDictionary *s in sizes) {
        int m = MAX(MGInt(s, @"width"), MGInt(s, @"height"));
        if (!largest || m > MAX(MGInt(largest, @"width"), MGInt(largest, @"height"))) largest = s;
        if (m >= wantPixels && (!best || m < MAX(MGInt(best, @"width"), MGInt(best, @"height")))) best = s;
    }
    return best ?: largest;
}

- (void)setThumbnail:(NSDictionary *)thumb width:(int)w height:(int)h {
    // Формат превью: jpeg/png — показываем; webp/tgs/webm на 10.8–10.9 декодировать нечем
    NSString *fmt = MGType(MGDict(thumb, @"format"));
    if (!thumb || !([fmt isEqualToString:@"thumbnailFormatJpeg"] || [fmt isEqualToString:@"thumbnailFormatPng"])) return;
    self.mediaFile = MGDict(thumb, @"file");
    self.mediaWidth = w > 0 ? w : MGInt(thumb, @"width");
    self.mediaHeight = h > 0 ? h : MGInt(thumb, @"height");
}

- (void)applyContent:(NSDictionary *)c {
    NSString *t = MGType(c);
    NSFont *font = MGBodyFont();
    NSColor *textColor = [NSColor colorWithCalibratedWhite:0.08 alpha:1];
    NSMutableAttributedString *body = [NSMutableAttributedString new];
    NSDictionary *greyAttrs = @{NSFontAttributeName: font, MGTextRoleAttribute: @"dim"};

    self.style = MGMessageStyleBubble;
    self.mediaFile = nil; self.fullMediaFile = nil; self.attachment = nil; self.attachmentName = nil;
    self.mediaIsVideo = NO; self.mediaIsRound = NO; self.mediaIsSticker = NO;
    self.audioFile = nil; self.audioIsVoice = NO; self.audioDuration = 0; self.audioTitle = nil; self.waveform = nil;

    if (self.forwardFrom) {
        NSDictionary *fa = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:11], MGTextRoleAttribute: @"accent"};
        [body appendAttributedString:[[NSAttributedString alloc]
            initWithString:[NSString stringWithFormat:MGL(@"Переслано от %@\n"), self.forwardFrom] attributes:fa]];
    }

    // Строка-вложение: серая, кликабельная (ссылка mgfile:<id> обрабатывается в контроллере)
    void (^attachLine)(NSString *, NSDictionary *, NSString *) = ^(NSString *label, NSDictionary *file, NSString *name) {
        NSMutableDictionary *a = [greyAttrs mutableCopy];
        if (file) {
            self.attachment = file;
            self.attachmentName = name;
            [a setObject:[NSURL URLWithString:[NSString stringWithFormat:@"mgfile:%d", MGInt(file, @"id")]] forKey:NSLinkAttributeName];
        }
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:label attributes:a]];
    };
    void (^caption)(void) = ^{
        NSDictionary *cap = MGDict(c, @"caption");
        if (MGTextOf(cap).length) {
            if (body.length) [body appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:greyAttrs]];
            [body appendAttributedString:MGAttributedFormattedText(cap, font, textColor)];
        }
    };
    CGFloat scale = [[NSScreen mainScreen] backingScaleFactor];

    if ([t isEqualToString:@"messageText"]) {
        [body appendAttributedString:MGAttributedFormattedText(MGDict(c, @"text"), font, textColor)];
    } else if ([t isEqualToString:@"messagePhoto"]) {
        NSDictionary *sz = MGPickPhotoSize(MGArray(MGDict(c, @"photo"), @"sizes"), (int)(320 * scale));
        self.mediaFile = MGDict(sz, @"photo");
        self.mediaWidth = MGInt(sz, @"width"); self.mediaHeight = MGInt(sz, @"height");
        self.fullMediaFile = MGDict(MGPickPhotoSize(MGArray(MGDict(c, @"photo"), @"sizes"), 100000), @"photo");
        caption();
    } else if ([t isEqualToString:@"messageVideo"] || [t isEqualToString:@"messageAnimation"]) {
        BOOL isVideo = [t isEqualToString:@"messageVideo"];
        NSDictionary *v = MGDict(c, isVideo ? @"video" : @"animation");
        [self setThumbnail:MGDict(v, @"thumbnail") width:MGInt(v, @"width") height:MGInt(v, @"height")];
        self.mediaIsVideo = YES;
        NSString *label = [NSString stringWithFormat:@"%@ %@ · %@", isVideo ? MGL(@"▶︎ Видео") : @"GIF",
                           MGFormatDuration(MGInt(v, @"duration")), MGFormatBytes(MGLong(MGDict(v, isVideo ? @"video" : @"animation"), @"size"))];
        attachLine(label, MGDict(v, isVideo ? @"video" : @"animation"), MGStr(v, @"file_name"));
        caption();
    } else if ([t isEqualToString:@"messageDocument"]) {
        NSDictionary *d = MGDict(c, @"document");
        NSDictionary *f = MGDict(d, @"document");
        NSString *name = MGStr(d, @"file_name");
        attachLine([NSString stringWithFormat:@"📎 %@ (%@)", name.length ? name : MGL(@"Файл"), MGFormatBytes(MGLong(f, @"size"))], f, name);
        caption();
    } else if ([t isEqualToString:@"messageAudio"]) {
        NSDictionary *a = MGDict(c, @"audio");
        NSString *title = MGStr(a, @"title"), *perf = MGStr(a, @"performer");
        NSString *label = title.length ? (perf.length ? [NSString stringWithFormat:@"%@ — %@", perf, title] : title) : (MGStr(a, @"file_name") ?: MGL(@"Аудио"));
        self.audioFile = MGDict(a, @"audio");
        self.audioDuration = MGInt(a, @"duration");
        self.audioTitle = label;
        self.attachment = MGDict(a, @"audio");
        self.attachmentName = MGStr(a, @"file_name");
        caption();
    } else if ([t isEqualToString:@"messageVoiceNote"]) {
        NSDictionary *v = MGDict(c, @"voice_note");
        self.audioFile = MGDict(v, @"voice");
        self.audioIsVoice = YES;
        self.audioDuration = MGInt(v, @"duration");
        self.waveform = MGDecodeWaveform(MGStr(v, @"waveform"));
        self.attachment = MGDict(v, @"voice");
        self.attachmentName = @"voice.ogg";
        caption();
    } else if ([t isEqualToString:@"messageVideoNote"]) {
        NSDictionary *v = MGDict(c, @"video_note");
        [self setThumbnail:MGDict(v, @"thumbnail") width:MGInt(v, @"length") height:MGInt(v, @"length")];
        self.mediaIsVideo = YES;
        self.mediaIsRound = YES;
        attachLine([NSString stringWithFormat:MGL(@"⏺ Видеосообщение (%@)"), MGFormatDuration(MGInt(v, @"duration"))],
                   MGDict(v, @"video"), @"video_note.mp4");
    } else if ([t isEqualToString:@"messageSticker"] && MGStickerImageFile(MGDict(c, @"sticker"))) {
        NSDictionary *st = MGDict(c, @"sticker");
        self.mediaFile = MGStickerImageFile(st);
        self.mediaWidth = MGInt(st, @"width") ?: 512;
        self.mediaHeight = MGInt(st, @"height") ?: 512;
        self.mediaIsSticker = YES;
    } else if ([t isEqualToString:@"messageSticker"] || [t isEqualToString:@"messageAnimatedEmoji"]) {
        NSString *e = [t isEqualToString:@"messageSticker"] ? MGStr(MGDict(c, @"sticker"), @"emoji") : MGStr(c, @"emoji");
        self.style = MGMessageStyleBigEmoji;
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:(e.length ? e : @"🖼")
            attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:48], MGTextRoleAttribute: @"body"}]];
    } else if ([t isEqualToString:@"messageContact"]) {
        NSDictionary *ct = MGDict(c, @"contact");
        NSString *n = [NSString stringWithFormat:@"%@ %@", MGStr(ct, @"first_name") ?: @"", MGStr(ct, @"last_name") ?: @""];
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:
            [NSString stringWithFormat:@"👤 %@\n%@", n, MGStr(ct, @"phone_number") ?: @""] attributes:greyAttrs]];
    } else if ([t isEqualToString:@"messageLocation"] || [t isEqualToString:@"messageVenue"]) {
        NSDictionary *loc = MGDict(c, @"location") ?: MGDict(MGDict(c, @"venue"), @"location");
        double lat = MGDouble(loc, @"latitude"), lon = MGDouble(loc, @"longitude");
        NSMutableDictionary *a = [greyAttrs mutableCopy];
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://maps.apple.com/?ll=%f,%f", lat, lon]];
        if (u) [a setObject:u forKey:NSLinkAttributeName];
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:
            [NSString stringWithFormat:MGL(@"📍 Геопозиция %.5f, %.5f"), lat, lon] attributes:a]];
    } else if ([t isEqualToString:@"messagePoll"]) {
        NSDictionary *p = MGDict(c, @"poll");
        NSMutableString *s = [NSMutableString stringWithFormat:@"📊 %@", MGTextOf(MGDict(p, @"question"))];
        for (NSDictionary *o in MGArray(p, @"options")) {
            [s appendFormat:@"\n  • %@ — %d%%", MGTextOf(MGDict(o, @"text")), MGInt(o, @"vote_percentage")];
        }
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:s
            attributes:@{NSFontAttributeName: font, MGTextRoleAttribute: @"body"}]];
    } else if ([t isEqualToString:@"messageText"] == NO && [MGContentSummary(c) length] &&
               ([t hasPrefix:@"messageChat"] || [t hasPrefix:@"messageBasicGroup"] || [t hasPrefix:@"messageSupergroup"] ||
                [t isEqualToString:@"messagePinMessage"] || [t isEqualToString:@"messageContactRegistered"] ||
                [t isEqualToString:@"messageScreenshotTaken"] || [t isEqualToString:@"messageCustomServiceAction"])) {
        self.style = MGMessageStyleService;
        NSString *actor = self.senderIsChat ? [[MGStore shared] chatWithId:self.senderId].title : MGUserName(self.senderId);
        NSString *s;
        if ([t isEqualToString:@"messageChatChangeTitle"])
            s = [NSString stringWithFormat:MGL(@"%@ изменил(а) название на «%@»"), actor, MGStr(c, @"title") ?: @""];
        else if ([t isEqualToString:@"messageBasicGroupChatCreate"] || [t isEqualToString:@"messageSupergroupChatCreate"])
            s = [NSString stringWithFormat:MGL(@"%@ создал(а) группу «%@»"), actor, MGStr(c, @"title") ?: @""];
        else if ([t isEqualToString:@"messageChatDeleteMember"] && MGLong(c, @"user_id") != self.senderId)
            s = [NSString stringWithFormat:MGL(@"%@ удалил(а) %@"), actor, MGUserName(MGLong(c, @"user_id"))];
        else if ([t isEqualToString:@"messageChatAddMembers"]) {
            NSMutableArray *names = [NSMutableArray array];
            for (NSNumber *uid in MGArray(c, @"member_user_ids")) [names addObject:MGUserName([uid longLongValue])];
            if (names.count == 1 && [[MGArray(c, @"member_user_ids") objectAtIndex:0] longLongValue] == self.senderId)
                s = [NSString stringWithFormat:MGL(@"%@ вступил(а) в группу"), actor];
            else
                s = [NSString stringWithFormat:MGL(@"%@ добавил(а) %@"), actor, [names componentsJoinedByString:@", "]];
        }
        else if ([t isEqualToString:@"messageCustomServiceAction"]) s = MGStr(c, @"text") ?: @"";
        else if ([t isEqualToString:@"messageScreenshotTaken"]) s = [NSString stringWithFormat:MGL(@"%@ сделал(а) снимок экрана"), actor];
        else s = [NSString stringWithFormat:@"%@ %@", actor, MGContentSummary(c)];
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:s
            attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:11], MGTextRoleAttribute: @"dim"}]];
    } else {
        [body appendAttributedString:[[NSAttributedString alloc] initWithString:MGContentSummary(c) attributes:greyAttrs]];
    }

    self.body = body;
    self.plainText = body.string;
    [self invalidateLayout];
}

@end
