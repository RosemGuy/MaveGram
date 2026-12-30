//
//  MGCells.m — отрисовка в стиле текущей темы (MGTheme).
//

#import "MGCells.h"
#import "MGStore.h"
#import "MGImageCache.h"
#import "MGTheme.h"
#import "MGUtil.h"
#import "MGMedia.h"

static NSParagraphStyle *MGTruncatingStyle(NSTextAlignment align) {
    NSMutableParagraphStyle *p = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    p.alignment = align;
    return p;
}

// Цвет имени автора: на тёмных темах светлее, на светлых — темнее
static NSColor *MGNameColor(long long peerId) {
    NSColor *c = MGPeerColor(peerId);
    return MGThemeIsDark() ? [c highlightWithLevel:0.35] : [c shadowWithLevel:0.15];
}

// Аватар с тенью, кольцом и бликом
void MGDrawGlossyAvatar(NSRect r, NSImage *img, NSString *title, long long peerId) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.35];
    sh.shadowBlurRadius = 2;
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:r] fill];
    [NSGraphicsContext restoreGraphicsState];

    MGDrawAvatar(r, img, title, peerId);

    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 0.5, 0.5)];
    [[NSColor colorWithCalibratedWhite:0 alpha:0.15] setStroke];
    [ring stroke];
}

#pragma mark - Row view

@implementation MGChatRowView
// Стандартное системное выделение (синее / серое в неактивном окне)
@end

#pragma mark - Chat cell

@implementation MGChatCellView {
    NSImage *_avatar;
    long long _avatarChatId;
    int _avatarFileId;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }

- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    [self setNeedsDisplay:YES];
}

- (void)setChat:(MGChat *)chat {
    _chat = chat;
    int fid = MGInt(chat.photoSmall, @"id");
    if (_avatarChatId != chat.chatId || _avatarFileId != fid) { _avatar = nil; _avatarChatId = chat.chatId; _avatarFileId = fid; }
    [self loadAvatar];
    [self setNeedsDisplay:YES];
}

- (void)loadAvatar {
    MGChat *chat = self.chat;
    NSDictionary *file = chat.photoSmall;
    if (!file) { _avatar = nil; return; }
    MGStore *store = [MGStore shared];
    MGImageCache *cache = [MGImageCache shared];
    NSString *path = [store localPathForFile:file];
    NSImage *hit = path ? [cache cachedImageForPath:path pointSize:48] : nil;
    if (hit) { _avatar = hit; return; }
    if (_avatar) return;
    long long cid = chat.chatId;
    [store fetchFile:file priority:4 completion:^(NSString *p) {
        [cache loadImageAtPath:p pointSize:48 completion:^(NSImage *img) {
            if (self.chat.chatId != cid || !img) return;
            self->_avatar = img;
            [self setNeedsDisplay:YES];
        }];
    }];
}

- (void)drawRect:(NSRect)dirty {
    MGChat *c = self.chat;
    if (!c) return;
    MGStore *store = [MGStore shared];
    BOOL sel = (self.backgroundStyle == NSBackgroundStyleDark);
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    NSColor *primary = sel ? [NSColor alternateSelectedControlTextColor] : [NSColor controlTextColor];
    NSColor *secondary = sel ? [NSColor colorWithCalibratedWhite:1 alpha:0.85] : [NSColor colorWithCalibratedWhite:0.45 alpha:1];
    BOOL muted = [store isChatMuted:c];

    MGDrawGlossyAvatar(NSMakeRect(10, floor((H - 48) / 2), 48, 48), _avatar, c.title, c.chatId);

    CGFloat x0 = 68, right = W - 10;

    // Время
    NSString *date = MGFormatListDate(c.lastDate);
    NSDictionary *dateAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: secondary};
    NSSize ds = [date sizeWithAttributes:dateAttrs];
    [date drawAtPoint:NSMakePoint(right - ds.width, 12) withAttributes:dateAttrs];

    // Название
    CGFloat tx = x0;
    NSString *title = c.title ?: @"";
    if (muted) title = [title stringByAppendingString:@" 🔇"];
    NSDictionary *ta = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:13], NSForegroundColorAttributeName: primary,
                         NSParagraphStyleAttributeName: MGTruncatingStyle(NSLeftTextAlignment)};
    [title drawWithRect:NSMakeRect(tx, 10, right - ds.width - 8 - tx, 18) options:NSStringDrawingUsesLineFragmentOrigin attributes:ta];

    // Бейдж
    CGFloat badgeW = 0;
    if (c.unreadCount > 0 || c.markedUnread || c.mentionCount > 0) {
        NSString *n = c.mentionCount > 0 ? @"@"
                    : (c.unreadCount > 0 ? (c.unreadCount > 999 ? @"999+" : [NSString stringWithFormat:@"%d", c.unreadCount]) : @"");
        badgeW = MGAquaBadgeWidth(n);
        MGAquaBadge(NSMakeRect(right - badgeW, 36, badgeW, 17), n, muted && c.mentionCount == 0, sel);
        badgeW += 8;
    } else if (c.pinned) {
        NSDictionary *pa = @{NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: secondary};
        [@"📌" drawAtPoint:NSMakePoint(right - 14, 36) withAttributes:pa];
        badgeW = 20;
    }

    // Превью
    NSString *action = [store actionTextForChat:c.chatId];
    NSMutableAttributedString *preview = [NSMutableAttributedString new];
    NSFont *pf = [NSFont systemFontOfSize:12];
    NSColor *accent = sel ? [NSColor whiteColor] : [NSColor colorWithCalibratedRed:0.2 green:0.4 blue:0.72 alpha:1];
    if (action) {
        [preview appendAttributedString:[[NSAttributedString alloc] initWithString:action
            attributes:@{NSFontAttributeName: pf, NSForegroundColorAttributeName: accent}]];
    } else {
        if (c.lastSender.length) {
            [preview appendAttributedString:[[NSAttributedString alloc] initWithString:[c.lastSender stringByAppendingString:@": "]
                attributes:@{NSFontAttributeName: pf, NSForegroundColorAttributeName: accent}]];
        }
        [preview appendAttributedString:[[NSAttributedString alloc] initWithString:c.lastText ?: @""
            attributes:@{NSFontAttributeName: pf, NSForegroundColorAttributeName: secondary}]];
    }
    NSMutableParagraphStyle *ps = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    ps.lineBreakMode = NSLineBreakByWordWrapping;
    [preview addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, preview.length)];
    [preview drawWithRect:NSMakeRect(x0, 30, right - badgeW - x0, 31)
                  options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine];

    if (!sel) {
        [[NSColor colorWithCalibratedWhite:0.88 alpha:1] setFill];
        NSRectFill(NSMakeRect(x0, H - 1, W - x0, 1));
    }
}

@end

#pragma mark - Message layout

static const CGFloat kAvatar = 34, kAvatarColumn = 44;
static const CGFloat kSide = 14, kPadH = 11, kPadV = 7, kNameH = 16, kTimeH = 14, kMediaInset = 3, kMaxMedia = 320, kRound = 220;

static NSSize MGMeasure(NSAttributedString *s, CGFloat maxW) {
    static NSTextStorage *ts;
    static NSLayoutManager *lm;
    static NSTextContainer *tc;
    if (!ts) {
        ts = [NSTextStorage new];
        lm = [NSLayoutManager new];
        tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(maxW, FLT_MAX)];
        tc.lineFragmentPadding = 0;
        [lm addTextContainer:tc];
        [ts addLayoutManager:lm];
    }
    if (!s.length) return NSZeroSize;
    tc.containerSize = NSMakeSize(maxW, FLT_MAX);
    [ts setAttributedString:s];
    [lm glyphRangeForTextContainer:tc];
    NSRect r = [lm usedRectForTextContainer:tc];
    [ts setAttributedString:[NSAttributedString new]];
    return NSMakeSize(ceil(r.size.width), ceil(r.size.height));
}

static NSDictionary *MGNameAttrs(MGMessage *m) {
    return @{NSFontAttributeName: [NSFont boldSystemFontOfSize:12],
             NSForegroundColorAttributeName: MGNameColor(m.senderId),
             NSParagraphStyleAttributeName: MGTruncatingStyle(NSLeftTextAlignment)};
}

static const CGFloat kReplyH = 34;

static NSDictionary *MGReplyNameAttrs(BOOL outgoing) {
    return @{NSFontAttributeName: [NSFont boldSystemFontOfSize:12],
             NSForegroundColorAttributeName: outgoing ? MGThemeBubbleText(YES) : MGThemeAccent(),
             NSParagraphStyleAttributeName: MGTruncatingStyle(NSLeftTextAlignment)};
}

static NSDictionary *MGReplyTextAttrs(BOOL outgoing) {
    return @{NSFontAttributeName: [NSFont systemFontOfSize:12],
             NSForegroundColorAttributeName: [MGThemeBubbleText(outgoing) colorWithAlphaComponent:0.75],
             NSParagraphStyleAttributeName: MGTruncatingStyle(NSLeftTextAlignment)};
}

static NSString *MGReplyName(MGMessage *m) { return m.replyName ?: MGL(@"Ответ"); }
static NSString *MGReplyText(MGMessage *m) {
    NSString *t = m.replyPreview ?: (m.replyResolving ? MGL(@"Загрузка…") : MGL(@"Сообщение удалено"));
    return [[t componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
}

static NSDictionary *MGTimeAttrs(BOOL outgoing) {
    return @{NSFontAttributeName: [NSFont systemFontOfSize:10], NSForegroundColorAttributeName: MGThemeBubbleDim(outgoing)};
}

static NSString *MGTimeString(MGMessage *m, BOOL read) {
    NSMutableString *s = [NSMutableString string];
    if (m.editDate > 0) [s appendString:MGL(@"изм. ")];
    [s appendString:MGFormatTime(m.date)];
    if (m.outgoing) {
        if (m.failed) [s appendString:@" ⚠︎"];
        else if (m.pending) [s appendString:@" ◷"];
        else [s appendString:read ? @" ✓✓" : @" ✓"];
    }
    return s;
}

@implementation MGMessageCellView {
    MGMessageTextView *_textView;
    NSImage *_media;
    NSImage *_avatar;
    NSDictionary *_avatarFile;
    MGMessageLayout _layout;
    NSInteger _themeIndex;
}

+ (MGMessageLayout)layoutForMessage:(MGMessage *)m width:(CGFloat)w {
    MGMessageLayout L;
    memset(&L, 0, sizeof(L));

    if (m.style == MGMessageStyleService) {
        NSSize ts = MGMeasure(m.body, MIN(w - 80, 420));
        NSRect pill = NSMakeRect(floor((w - ts.width - 24) / 2), 5, ts.width + 24, ts.height + 8);
        L.bubble = pill;
        L.text = NSMakeRect(pill.origin.x + 12, pill.origin.y + 4, ts.width, ts.height);
        L.height = NSMaxY(pill) + 5;
        return L;
    }

    CGFloat indent = m.avatarColumn ? kAvatarColumn : 0;
    CGFloat leftX = kSide + indent;
    CGFloat maxBubble = floor(MIN(w - 2 * kSide - 50 - indent, MAX(260, w * 0.68)));
    if (maxBubble < 120) maxBubble = 120;
    NSSize timeSize = [MGTimeString(m, YES) sizeWithAttributes:MGTimeAttrs(m.outgoing)];

    if (m.style == MGMessageStyleBigEmoji) {
        NSSize ts = MGMeasure(m.body, maxBubble);
        CGFloat bw = MAX(ts.width, timeSize.width + 12);
        CGFloat x = m.outgoing ? w - kSide - bw : leftX;
        L.text = NSMakeRect(x, 4, ts.width, ts.height);
        L.time = NSMakeRect(x + bw - timeSize.width - 6, NSMaxY(L.text) + 1, timeSize.width, kTimeH);
        L.bubble = NSZeroRect;
        L.height = MAX(NSMaxY(L.time) + 8, m.showsAvatar ? kAvatar + 8 : 0);
        if (m.showsAvatar) L.avatar = NSMakeRect(kSide - 2, L.height - 4 - kAvatar, kAvatar, kAvatar);
        return L;
    }

    CGFloat textMax = maxBubble - 2 * kPadH;
    NSSize ts = MGMeasure(m.body, textMax);
    CGFloat nameW = 0;
    if (m.showsSender && m.senderName.length)
        nameW = MIN(ceil([m.senderName sizeWithAttributes:MGNameAttrs(m)].width), textMax);

    NSSize ms = NSZeroSize;
    if (m.mediaFile && m.mediaIsRound) {
        ms = NSMakeSize(kRound, kRound);
    } else if (m.mediaFile && m.mediaIsSticker) {
        CGFloat s = 160.0 / MAX(1, MAX(m.mediaWidth, m.mediaHeight));
        ms = NSMakeSize(round(MAX(1, m.mediaWidth) * s), round(MAX(1, m.mediaHeight) * s));
    } else if (m.mediaFile && m.mediaWidth > 0 && m.mediaHeight > 0) {
        CGFloat maxW = MIN(maxBubble - 2 * kMediaInset, kMaxMedia), maxH = kMaxMedia;
        CGFloat s = MIN(maxW / m.mediaWidth, maxH / m.mediaHeight);
        if (s > 1 && MAX(m.mediaWidth, m.mediaHeight) >= 160) s = 1;
        if (s > 2) s = 2;
        ms = NSMakeSize(MAX(60, round(m.mediaWidth * s)), MAX(40, round(m.mediaHeight * s)));
    }

    CGFloat replyW = 0;
    if (m.replyToMessageId) {
        CGFloat nw = [MGReplyName(m) sizeWithAttributes:MGReplyNameAttrs(m.outgoing)].width;
        CGFloat tw = [MGReplyText(m) sizeWithAttributes:MGReplyTextAttrs(m.outgoing)].width;
        replyW = MIN(ceil(MAX(nw, tw)) + 10, textMax);
    }
    CGFloat contentW = MAX(MAX(MAX(ts.width, nameW), timeSize.width), replyW);
    if (m.audioFile) contentW = MAX(contentW, MIN(260, textMax));
    CGFloat bw = MAX(contentW + 2 * kPadH, ms.width + 2 * kMediaInset);
    bw = MIN(MAX(bw, 64), MAX(maxBubble, ms.width + 2 * kMediaInset));

    CGFloat y = 0;
    if (nameW > 0) { L.name = NSMakeRect(kPadH, kPadV - 1, bw - 2 * kPadH, kNameH); y = kPadV - 1 + kNameH; }
    if (replyW > 0) {
        y = (y > 0 ? y + 2 : kPadV);
        L.reply = NSMakeRect(kPadH, y, bw - 2 * kPadH, kReplyH);
        y += kReplyH + 2;
    }
    if (ms.width > 0) {
        y += (y > 0 ? 3 : kMediaInset);
        L.media = NSMakeRect(floor((bw - ms.width) / 2), y, ms.width, ms.height);
        y += ms.height + (ts.height > 0 ? 6 : 3);
    } else {
        y = MAX(y, kPadV);
    }
    if (m.audioFile) {
        L.audio = NSMakeRect(kPadH - 3, y, bw - 2 * kPadH + 3, 40);
        y += 40 + (ts.height > 0 ? 4 : 0);
    }
    if (ts.height > 0) { L.text = NSMakeRect(kPadH, y, textMax, ts.height); y += ts.height; }
    L.time = NSMakeRect(bw - kPadH - timeSize.width, y + 1, timeSize.width, kTimeH);
    y += kTimeH + 5;

    CGFloat bx = m.outgoing ? w - kSide - bw : leftX;
    L.bubble = NSMakeRect(bx, 4, bw, y);
    NSPoint o = L.bubble.origin;
    L.name = NSOffsetRect(L.name, o.x, o.y);
    if (!NSIsEmptyRect(L.reply)) L.reply = NSOffsetRect(L.reply, o.x, o.y);
    L.media = NSOffsetRect(L.media, o.x, o.y);
    L.text = NSOffsetRect(L.text, o.x, o.y);
    L.time = NSOffsetRect(L.time, o.x, o.y);
    if (!NSIsEmptyRect(L.audio)) L.audio = NSOffsetRect(L.audio, o.x, o.y);
    L.height = MAX(NSMaxY(L.bubble) + 4, m.showsAvatar ? kAvatar + 8 : 0);
    if (m.showsAvatar) L.avatar = NSMakeRect(kSide - 2, NSMaxY(L.bubble) - kAvatar, kAvatar, kAvatar);
    return L;
}

+ (CGFloat)heightForMessage:(MGMessage *)m width:(CGFloat)width {
    if (m.layoutWidth != width) {
        m.layoutHeight = [self layoutForMessage:m width:width].height;
        m.layoutWidth = width;
    }
    return m.layoutHeight;
}

- (id)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _textView = [[MGMessageTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        _textView.editable = NO;
        _textView.selectable = YES;
        _textView.drawsBackground = NO;
        _textView.textContainerInset = NSZeroSize;
        _textView.textContainer.lineFragmentPadding = 0;
        _textView.textContainer.widthTracksTextView = YES;
        _textView.verticallyResizable = NO;
        _textView.horizontallyResizable = NO;
        [self addSubview:_textView];
        _themeIndex = -1;
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setOwner:(id<MGMessageCellOwner>)owner {
    _owner = owner;
    _textView.delegate = owner;
}

- (BOOL)usesPillStyle:(MGMessage *)m {
    return m.style == MGMessageStyleService;
}

- (void)setMessage:(MGMessage *)m {
    BOOL same = (_message == m) && _themeIndex == MGThemeIndex();
    if (_message != m) _media = nil;
    _message = m;
    _textView.message = m;
    if (!same) {
        _themeIndex = MGThemeIndex();
        NSAttributedString *body = m.body ?: [NSAttributedString new];
        if ([self usesPillStyle:m]) {
            NSMutableAttributedString *w = [body mutableCopy];
            [w addAttribute:NSForegroundColorAttributeName value:[NSColor whiteColor] range:NSMakeRange(0, w.length)];
            body = w;
        } else {
            BOOL bubbleColors = m.style == MGMessageStyleBubble && !m.mediaIsRound && !m.mediaIsSticker;
            body = MGThemeApplyRoles(body, bubbleColors ? m.outgoing : NO);
        }
        [_textView.textStorage setAttributedString:body];
        [_textView setSelectedRange:NSMakeRange(0, 0)];
        NSColor *link = m.outgoing ? MGThemeBubbleText(YES) : MGThemeLink();
        _textView.linkTextAttributes = @{NSForegroundColorAttributeName: link,
                                         NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle),
                                         NSCursorAttributeName: [NSCursor pointingHandCursor]};
        _textView.selectedTextAttributes = @{NSBackgroundColorAttributeName:
                                                 [MGThemeAccent() colorWithAlphaComponent:0.45]};
    }
    [self relayout];
    [self loadMedia];
    [self loadAvatar];
}

- (void)loadAvatar {
    MGMessage *m = _message;
    if (!m.showsAvatar) { _avatar = nil; _avatarFile = nil; return; }
    MGStore *store = [MGStore shared];
    NSDictionary *file = [store photoForSender:m.senderId isChat:m.senderIsChat];
    if (MGInt(file, @"id") != MGInt(_avatarFile, @"id") || !file) _avatar = nil;
    _avatarFile = file;
    if (!file || _avatar) return;
    MGImageCache *cache = [MGImageCache shared];
    NSString *path = [store localPathForFile:file];
    NSImage *hit = path ? [cache cachedImageForPath:path pointSize:kAvatar] : nil;
    if (hit) { _avatar = hit; return; }
    long long sid = m.senderId;
    [store fetchFile:file priority:6 completion:^(NSString *p) {
        [cache loadImageAtPath:p pointSize:kAvatar completion:^(NSImage *img) {
            if (self.message.senderId != sid || !img) return;
            self->_avatar = img;
            [self setNeedsDisplayInRect:NSInsetRect(self->_layout.avatar, -4, -4)];
        }];
    }];
}

- (void)relayout {
    if (!_message) return;
    _layout = [MGMessageCellView layoutForMessage:_message width:self.bounds.size.width];
    [self.window invalidateCursorRectsForView:self];
    _textView.hidden = NSIsEmptyRect(_layout.text);
    [_textView setFrame:_layout.text];
    [self setNeedsDisplay:YES];
}

- (void)setFrameSize:(NSSize)size {
    BOOL changed = size.width != self.frame.size.width;
    [super setFrameSize:size];
    if (changed) [self relayout];
}

- (void)refreshStatus { [self setNeedsDisplayInRect:NSInsetRect(_layout.time, -6, -3)]; }

- (void)loadMedia {
    MGMessage *m = _message;
    if (!m.mediaFile || _media) return;
    CGFloat points = MAX(_layout.media.size.width, _layout.media.size.height);
    if (points <= 0) return;
    MGStore *store = [MGStore shared];
    MGImageCache *cache = [MGImageCache shared];
    NSString *path = [store localPathForFile:m.mediaFile];
    NSImage *hit = path ? [cache cachedImageForPath:path pointSize:points] : nil;
    if (hit) { _media = hit; return; }
    [store fetchFile:m.mediaFile priority:16 completion:^(NSString *p) {
        [cache loadImageAtPath:p pointSize:points completion:^(NSImage *img) {
            if (self.message != m || !img) return;
            self->_media = img;
            [self setNeedsDisplayInRect:NSInsetRect(self->_layout.media, -4, -4)];
        }];
    }];
}

- (void)drawBubble:(MGMessage *)m {
    NSRect b = NSInsetRect(_layout.bubble, 0.5, 0.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:b xRadius:14 yRadius:14];
    BOOL out = m.outgoing;
    // Тень «пузыря»
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:MGThemeIsDark() ? 0.5 : 0.22];
    sh.shadowBlurRadius = 3;
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [MGThemeBubble(out, NO) setFill];
    [path fill];
    [NSGraphicsContext restoreGraphicsState];
    // Глянец
    CGFloat gloss = MGThemeIsDark() ? 0.09 : (out ? 0.40 : 0.55);
    MGThemeGloss(path, MGThemeBubble(out, YES), MGThemeBubble(out, NO), gloss);
    // Кромка: тёмная снаружи, светлая внутренняя линия сверху
    [MGThemeBubbleStroke(out) setStroke];
    [path setLineWidth:1];
    [path stroke];
    NSBezierPath *inner = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 1, 1) xRadius:13 yRadius:13];
    [[NSColor colorWithCalibratedWhite:1 alpha:MGThemeIsDark() ? 0.07 : 0.5] setStroke];
    [inner stroke];
}

- (void)drawMedia:(MGMessage *)m {
    NSRect r = _layout.media;
    if (m.mediaIsSticker) {
        // Стикер — как есть, с прозрачностью, вписан в рамку
        if (!_media) return;
        NSSize is = _media.size;
        CGFloat s = MIN(r.size.width / MAX(1, is.width), r.size.height / MAX(1, is.height));
        NSRect dst = NSMakeRect(NSMidX(r) - is.width * s / 2, NSMidY(r) - is.height * s / 2, is.width * s, is.height * s);
        [_media drawInRect:dst fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
        return;
    }
    NSBezierPath *clip = m.mediaIsRound ? [NSBezierPath bezierPathWithOvalInRect:r]
                                        : [NSBezierPath bezierPathWithRoundedRect:r xRadius:11 yRadius:11];
    if (m.mediaIsRound) {
        [NSGraphicsContext saveGraphicsState];
        NSShadow *sh = [NSShadow new];
        sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.55];
        sh.shadowBlurRadius = 5; sh.shadowOffset = NSMakeSize(0, -2);
        [sh set];
        [[NSColor blackColor] setFill];
        [clip fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    [NSGraphicsContext saveGraphicsState];
    [clip addClip];
    if (_media) {
        // заполняем область с обрезкой по краям (aspect fill)
        NSSize is = _media.size;
        CGFloat s = MAX(r.size.width / MAX(1, is.width), r.size.height / MAX(1, is.height));
        NSRect dst = NSMakeRect(NSMidX(r) - is.width * s / 2, NSMidY(r) - is.height * s / 2, is.width * s, is.height * s);
        [_media drawInRect:dst fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
    } else {
        [[NSColor colorWithCalibratedWhite:MGThemeIsDark() ? 0.25 : 0.85 alpha:1] setFill];
        NSRectFill(r);
    }
    [NSGraphicsContext restoreGraphicsState];
    // Стеклянное кольцо
    [[NSColor colorWithCalibratedWhite:1 alpha:m.mediaIsRound ? 0.35 : 0.12] setStroke];
    [clip setLineWidth:m.mediaIsRound ? 2 : 1];
    [clip stroke];

    if (m.mediaIsVideo) {
        NSRect c = NSMakeRect(NSMidX(r) - 22, NSMidY(r) - 22, 44, 44);
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:c];
        MGThemeGloss(circle, [NSColor colorWithCalibratedWhite:0 alpha:0.45], [NSColor colorWithCalibratedWhite:0 alpha:0.7], 0.25);
        [[NSColor colorWithCalibratedWhite:1 alpha:0.6] setStroke];
        [circle stroke];
        NSBezierPath *tri = [NSBezierPath bezierPath];
        [tri moveToPoint:NSMakePoint(NSMinX(c) + 17, NSMinY(c) + 12)];
        [tri lineToPoint:NSMakePoint(NSMinX(c) + 17, NSMaxY(c) - 12)];
        [tri lineToPoint:NSMakePoint(NSMaxX(c) - 12, NSMidY(c))];
        [tri closePath];
        [[NSColor whiteColor] setFill];
        [tri fill];
    }
}

// Плеер: круглая кнопка ▶/❚❚ + волна (голосовое) или полоса (музыка) + время
- (NSRect)audioTrackRect { return NSMakeRect(NSMinX(_layout.audio) + 44, NSMinY(_layout.audio) + 6, NSWidth(_layout.audio) - 48, 18); }

- (void)drawAudio:(MGMessage *)m {
    MGAudioPlayer *ap = [MGAudioPlayer shared];
    BOOL out = m.outgoing;
    BOOL playing = [ap isPlaying:m], loading = [ap isLoading:m];
    double prog = [ap progressFor:m];
    NSRect a = _layout.audio;
    NSColor *accent = out ? MGThemeBubbleText(YES) : MGThemeAccent();
    NSColor *glyph = out ? MGThemeBubble(YES, NO) : [NSColor whiteColor];
    NSColor *dim = MGThemeBubbleDim(out);

    NSRect c = NSMakeRect(NSMinX(a), NSMinY(a) + 2, 36, 36);
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:c];
    MGThemeGloss(circle, [accent highlightWithLevel:0.15], [accent shadowWithLevel:0.1], 0.25);
    [glyph setFill];
    if (loading) {
        NSDictionary *la = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:13], NSForegroundColorAttributeName: glyph};
        NSSize s = [@"…" sizeWithAttributes:la];
        [@"…" drawAtPoint:NSMakePoint(NSMidX(c) - s.width / 2, NSMidY(c) - s.height / 2 - 2) withAttributes:la];
    } else if (playing) {
        NSRectFill(NSMakeRect(NSMidX(c) - 6, NSMidY(c) - 7, 4, 14));
        NSRectFill(NSMakeRect(NSMidX(c) + 2, NSMidY(c) - 7, 4, 14));
    } else {
        NSBezierPath *tri = [NSBezierPath bezierPath];
        [tri moveToPoint:NSMakePoint(NSMidX(c) - 4, NSMidY(c) - 8)];
        [tri lineToPoint:NSMakePoint(NSMidX(c) - 4, NSMidY(c) + 8)];
        [tri lineToPoint:NSMakePoint(NSMidX(c) + 8, NSMidY(c))];
        [tri closePath];
        [tri fill];
    }

    NSRect tr = [self audioTrackRect];
    double f = prog < 0 ? 0 : prog;
    if (m.audioIsVoice && m.waveform.count) {
        NSInteger bars = MAX(1, (NSInteger)floor(tr.size.width / 3));
        for (NSInteger i = 0; i < bars; i++) {
            NSUInteger wi = (NSUInteger)((double)i / bars * m.waveform.count);
            CGFloat v = [[m.waveform objectAtIndex:MIN(wi, m.waveform.count - 1)] doubleValue] / 31.0;
            CGFloat h = MAX(2, round(v * tr.size.height));
            [((double)i / bars < f ? accent : [dim colorWithAlphaComponent:0.55]) setFill];
            NSRectFill(NSMakeRect(NSMinX(tr) + i * 3, NSMaxY(tr) - h, 2, h));
        }
    } else {
        if (m.audioTitle.length) {
            NSMutableParagraphStyle *ps = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
            ps.lineBreakMode = NSLineBreakByTruncatingTail;
            [m.audioTitle drawWithRect:NSMakeRect(NSMinX(tr), NSMinY(tr) - 3, tr.size.width, 15) options:NSStringDrawingUsesLineFragmentOrigin
                            attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:12], NSParagraphStyleAttributeName: ps,
                                         NSForegroundColorAttributeName: MGThemeBubbleText(out)}];
        }
        NSRect bar = NSMakeRect(NSMinX(tr), NSMaxY(tr) - 3, tr.size.width, 3);
        [[dim colorWithAlphaComponent:0.4] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.5 yRadius:1.5] fill];
        [accent setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(bar.origin.x, bar.origin.y, bar.size.width * f, 3) xRadius:1.5 yRadius:1.5] fill];
    }
    int secs = prog >= 0 ? (int)[ap currentTimeFor:m] : m.audioDuration;
    NSString *t = MGFormatDuration(secs);
    [t drawAtPoint:NSMakePoint(NSMinX(tr), NSMaxY(tr) + 2)
    withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:10], NSForegroundColorAttributeName: dim}];
}

- (void)drawReply:(MGMessage *)m {
    NSRect r = _layout.reply;
    BOOL out = m.outgoing;
    NSRect bar = NSMakeRect(NSMinX(r), NSMinY(r) + 2, 2, r.size.height - 4);
    [(out ? [MGThemeBubbleText(YES) colorWithAlphaComponent:0.8] : MGThemeAccent()) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1 yRadius:1] fill];
    CGFloat x = NSMinX(r) + 8, w = r.size.width - 8;
    [MGReplyName(m) drawWithRect:NSMakeRect(x, NSMinY(r) + 1, w, 16) options:NSStringDrawingUsesLineFragmentOrigin
                      attributes:MGReplyNameAttrs(out)];
    [MGReplyText(m) drawWithRect:NSMakeRect(x, NSMinY(r) + 17, w, 16) options:NSStringDrawingUsesLineFragmentOrigin
                      attributes:MGReplyTextAttrs(out)];
}

- (void)resetCursorRects {
    if (!NSIsEmptyRect(_layout.reply)) [self addCursorRect:_layout.reply cursor:[NSCursor pointingHandCursor]];
}

- (void)refreshAudio { if (!NSIsEmptyRect(_layout.audio)) [self setNeedsDisplayInRect:_layout.audio]; }

- (void)drawRect:(NSRect)dirty {
    MGMessage *m = _message;
    if (!m) return;

    if (m.style == MGMessageStyleService) {
        MGThemePill(_layout.bubble);
        return;
    }

    if (m.showsAvatar && !NSIsEmptyRect(_layout.avatar))
        MGDrawGlossyAvatar(_layout.avatar, _avatar, m.senderName ?: @"?", m.senderId);

    BOOL plain = (m.style == MGMessageStyleBigEmoji) || m.mediaIsRound || m.mediaIsSticker;
    if (m.style == MGMessageStyleBubble && !plain) [self drawBubble:m];

    if (!NSIsEmptyRect(_layout.name)) {
        [m.senderName drawWithRect:_layout.name options:NSStringDrawingUsesLineFragmentOrigin attributes:MGNameAttrs(m)];
    }
    if (!NSIsEmptyRect(_layout.reply)) [self drawReply:m];
    if (m.flashUntil > [NSDate timeIntervalSinceReferenceDate]) {
        // Подсветка после перехода по ответу или упоминанию
        NSRect fr = NSInsetRect(m.style == MGMessageStyleBubble && !plain ? _layout.bubble : NSInsetRect(self.bounds, 0, 1), -2, -2);
        [[MGThemeAccent() colorWithAlphaComponent:0.22] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:fr xRadius:15 yRadius:15] fill];
    }
    if (!NSIsEmptyRect(_layout.media) && NSIntersectsRect(dirty, NSInsetRect(_layout.media, -6, -6))) [self drawMedia:m];
    if (!NSIsEmptyRect(_layout.audio) && NSIntersectsRect(dirty, _layout.audio)) [self drawAudio:m];

    BOOL read = [self.owner isMessageRead:m];
    NSString *time = MGTimeString(m, read);
    NSMutableDictionary *ta = [MGTimeAttrs(plain ? NO : m.outgoing) mutableCopy];
    if (m.outgoing && read && !plain) [ta setObject:MGThemeIsDark() ? MGThemeAccentLight() : MGThemeBubbleDim(YES)
                                              forKey:NSForegroundColorAttributeName];
    NSSize ts = [time sizeWithAttributes:ta];
    NSPoint tp = NSMakePoint(NSMaxX(_layout.time) - ts.width, _layout.time.origin.y);
    if (plain) {
        // на фоне ленты время — в плашке, чтобы читалось на любой теме
        NSRect pill = NSMakeRect(tp.x - 6, tp.y - 1, ts.width + 12, ts.height + 2);
        MGThemePill(pill);
        [ta setObject:[NSColor whiteColor] forKey:NSForegroundColorAttributeName];
    }
    [time drawAtPoint:tp withAttributes:ta];
}

- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    if (!NSIsEmptyRect(_layout.reply) && NSPointInRect(p, _layout.reply)) {
        [self.owner messageCell:self clickedReplyOf:_message];
        return;
    }
    // Двойной щелчок по сообщению — ответить, как в Telegram
    if (e.clickCount == 2 && _message.style != MGMessageStyleService) {
        [self.owner replyToMessage:_message];
        return;
    }
    if (!NSIsEmptyRect(_layout.media) && NSPointInRect(p, _layout.media)) {
        [self.owner messageCell:self clickedMediaOf:_message];
        return;
    }
    if (!NSIsEmptyRect(_layout.audio) && NSPointInRect(p, _layout.audio)) {
        MGAudioPlayer *ap = [MGAudioPlayer shared];
        NSRect tr = [self audioTrackRect];
        // Клик по волне у играющего сообщения — перемотка
        if ([ap progressFor:_message] >= 0 && p.x >= NSMinX(tr)) [ap seek:_message toFraction:(p.x - NSMinX(tr)) / tr.size.width];
        else [self.owner messageCell:self toggleAudioOf:_message];
        [self refreshAudio];
        return;
    }
    [super mouseDown:e];
}

- (NSMenu *)menuForEvent:(NSEvent *)e {
    return [self.owner menuForMessage:_message];
}

@end

@implementation MGMessageTextView

- (NSMenu *)menuForEvent:(NSEvent *)e {
    NSMenu *base = [super menuForEvent:e];
    id<MGMessageCellOwner> owner = (id)self.delegate;
    NSMenu *extra = [owner menuForMessage:self.message];
    if (!extra.numberOfItems) return base;
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    if (self.selectedRange.length) {
        [menu addItemWithTitle:MGL(@"Копировать") action:@selector(copy:) keyEquivalent:@""];
        [menu addItem:[NSMenuItem separatorItem]];
    }
    for (NSMenuItem *it in [extra.itemArray copy]) {
        [extra removeItem:it];
        [menu addItem:it];
    }
    return menu;
}

@end

#pragma mark - Day separator

@implementation MGDayCellView

- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirty {
    NSDictionary *a = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:11],
                        NSForegroundColorAttributeName: [NSColor whiteColor]};
    NSSize s = [self.text sizeWithAttributes:a];
    NSRect pill = NSMakeRect(floor((self.bounds.size.width - s.width - 24) / 2), 7, s.width + 24, s.height + 6);
    MGThemePill(pill);
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.5];
    sh.shadowOffset = NSMakeSize(0, -1);
    [NSGraphicsContext saveGraphicsState];
    [sh set];
    [self.text drawAtPoint:NSMakePoint(pill.origin.x + 12, pill.origin.y + 3) withAttributes:a];
    [NSGraphicsContext restoreGraphicsState];
}

@end

#pragma mark - Table / input

@implementation MGPassThroughTableView

- (BOOL)validateProposedFirstResponder:(NSResponder *)responder forEvent:(NSEvent *)event {
    return YES;
}

@end

@implementation MGInputTextView

- (void)drawRect:(NSRect)r {
    [super drawRect:r];
    if (self.string.length || !self.placeholder) return;
    NSDictionary *a = @{NSFontAttributeName: self.font ?: [NSFont systemFontOfSize:13],
                        NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.6 alpha:1]};
    NSPoint p = NSMakePoint(self.textContainerInset.width + self.textContainer.lineFragmentPadding,
                            self.textContainerInset.height);
    [self.placeholder drawAtPoint:p withAttributes:a];
}

- (void)didChangeText {
    [super didChangeText];
    [self setNeedsDisplay:YES];
}

// Кольцо фокуса рисует подложка поля (MGInsetView)
- (void)setWellFocused:(BOOL)f {
    NSView *well = self.enclosingScrollView.superview;
    if ([well respondsToSelector:@selector(setFocused:)]) {
        [well setValue:@(f) forKey:@"focused"];
        [well setNeedsDisplay:YES];
    }
}
- (BOOL)becomeFirstResponder {
    BOOL ok = [super becomeFirstResponder];
    if (ok) [self setWellFocused:YES];
    [self setNeedsDisplay:YES];
    return ok;
}
- (BOOL)resignFirstResponder {
    BOOL ok = [super resignFirstResponder];
    if (ok) [self setWellFocused:NO];
    [self setNeedsDisplay:YES];
    return ok;
}

@end
