//
//  MGProfile.m
//

#import "MGProfile.h"
#import "MGModels.h"
#import "MGStore.h"
#import "MGTDClient.h"
#import "MGImageCache.h"
#import "MGCells.h"
#import "MGUtil.h"

@interface MGProfileAvatar : NSView
@property (nonatomic, strong) NSImage *image;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) long long peerId;
@end

@implementation MGProfileAvatar
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    MGDrawGlossyAvatar(NSInsetRect(self.bounds, 3, 3), self.image, self.title ?: @"", self.peerId);
}
@end

@implementation MGProfile {
    MGChat *_chat;
    NSPopover *_popover;
    NSDictionary *_full;      // userFullInfo / supergroupFullInfo / basicGroupFullInfo
    NSView *_anchor;
    BOOL _shown;
    NSImage *_avatar;
}

static MGProfile *gCurrent;

- (void)loadView { self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 320, 120)]; }

+ (void)showForChat:(MGChat *)chat relativeToView:(NSView *)view {
    if (gCurrent) [gCurrent->_popover close];
    MGProfile *p = [MGProfile new];
    p->_chat = chat;
    NSPopover *pop = [NSPopover new];
    pop.behavior = NSPopoverBehaviorTransient;
    pop.animates = NO;
    pop.contentViewController = p;
    p->_popover = pop;
    gCurrent = p;
    p->_anchor = view;
    // Показываем, когда придут полные сведения (или через 0.5 с): поповер не меняет размер на глазах
    [p loadFullInfo];
    [p loadAvatar];
    [p performSelector:@selector(present) withObject:nil afterDelay:0.5];
}

- (void)present {
    if (_shown || gCurrent != self) return;
    _shown = YES;
    [self rebuild];
    NSRect r = NSMakeRect(12, 0, 300, _anchor.bounds.size.height);
    [_popover showRelativeToRect:r ofView:_anchor preferredEdge:[_anchor isFlipped] ? NSMaxYEdge : NSMinYEdge];
}

#pragma mark Data

- (MGUser *)user {
    return (_chat.kind == MGChatKindPrivate || _chat.kind == MGChatKindSecret) ? [[MGStore shared] userWithId:_chat.privateUserId] : nil;
}

- (void)loadFullInfo {
    MGStore *store = [MGStore shared];
    NSDictionary *req = nil;
    if ([self user]) req = @{@"@type": @"getUserFullInfo", @"user_id": @(_chat.privateUserId)};
    else if (_chat.supergroupId) req = @{@"@type": @"getSupergroupFullInfo", @"supergroup_id": @(_chat.supergroupId)};
    else if (_chat.basicGroupId) req = @{@"@type": @"getBasicGroupFullInfo", @"basic_group_id": @(_chat.basicGroupId)};
    if (!req) { [self present]; return; }
    (void)store;
    [[MGTDClient shared] send:req handler:^(NSDictionary *r) {
        if (MGIsError(r)) return;
        self->_full = r;
        if (self->_shown) [self rebuild]; else [self present];
    }];
}

- (void)loadAvatar {
    NSDictionary *file = _chat.photoSmall;
    if (!file) return;
    MGStore *store = [MGStore shared];
    [store fetchFile:file priority:8 completion:^(NSString *p) {
        [[MGImageCache shared] loadImageAtPath:p pointSize:72 completion:^(NSImage *img) {
            if (!img) return;
            self->_avatar = img;
            if (self->_shown) [self rebuild];
        }];
    }];
}

#pragma mark Layout

static NSTextField *MGLabel(NSString *s, NSFont *f, NSColor *c, NSTextAlignment a) {
    NSTextField *l = [[NSTextField alloc] initWithFrame:NSZeroRect];
    l.bezeled = NO; l.drawsBackground = NO; l.editable = NO; l.selectable = YES;
    l.stringValue = s ?: @"";
    l.font = f; l.textColor = c; l.alignment = a;
    [[l cell] setWraps:YES];
    [[l cell] setLineBreakMode:NSLineBreakByWordWrapping];
    return l;
}

static CGFloat MGHeightFor(NSTextField *l, CGFloat w) {
    return ceil([[l cell] cellSizeForBounds:NSMakeRect(0, 0, w, 10000)].height);
}

// Строки вида «подпись | значение»; ссылки — кликабельные
- (NSArray *)rows {
    NSMutableArray *rows = [NSMutableArray array];
    MGStore *store = [MGStore shared];
    MGUser *u = [self user];
    if (u) {
        if (u.phone.length) [rows addObject:@[MGL(@"мобильный"), [@"+" stringByAppendingString:u.phone]]];
        if (u.username.length) [rows addObject:@[MGL(@"имя польз."), [@"@" stringByAppendingString:u.username],
                                                 [NSString stringWithFormat:@"https://t.me/%@", u.username]]];
        NSString *bio = MGStr(MGDict(_full, @"bio"), @"text");
        if (bio.length) [rows addObject:@[MGL(@"о себе"), bio]];
        if (u.isBot) [rows addObject:@[MGL(@"тип"), MGL(@"бот")]];
    } else {
        NSDictionary *sg = [store supergroupForChat:_chat];
        NSString *username = MGFirst(MGArray(MGDict(sg, @"usernames"), @"active_usernames"));
        if (username.length) [rows addObject:@[MGL(@"ссылка"), [@"t.me/" stringByAppendingString:username],
                                               [NSString stringWithFormat:@"https://t.me/%@", username]]];
        else {
            NSString *invite = MGStr(MGDict(_full, @"invite_link"), @"invite_link");
            if (invite.length) [rows addObject:@[MGL(@"приглашение"), invite, invite]];
        }
        NSString *desc = MGStr(_full, @"description");
        if (desc.length) [rows addObject:@[MGL(@"описание"), desc]];
        int members = MGInt(_full, @"member_count") ?: MGInt(sg, @"member_count") ?: MGInt([store basicGroupForChat:_chat], @"member_count");
        if (members > 0) [rows addObject:@[_chat.kind == MGChatKindChannel ? MGL(@"подписчики") : MGL(@"участники"),
                                           [NSString stringWithFormat:@"%d", members]]];
    }
    return rows;
}

- (void)rebuild {
    const CGFloat W = 320, labelW = 86, gap = 8, valueX = 20 + labelW + gap, valueW = W - valueX - 18;
    MGStore *store = [MGStore shared];
    NSView *v = self.view;   // контейнер остаётся тем же, меняем содержимое
    [v setSubviews:@[]];
    NSMutableArray *placed = [NSMutableArray array];   // (view, y-сверху, height)
    CGFloat y = 16;

    MGProfileAvatar *av = [[MGProfileAvatar alloc] initWithFrame:NSMakeRect(18, y, 70, 70)];
    av.image = _avatar; av.title = _chat.title; av.peerId = _chat.chatId;
    [placed addObject:@[av, @(y), @70]];
    NSTextField *name = MGLabel(_chat.title, [NSFont boldSystemFontOfSize:15], [NSColor controlTextColor], NSLeftTextAlignment);
    CGFloat nameH = MGHeightFor(name, W - 110);
    name.frame = NSMakeRect(100, 0, W - 116, nameH);
    NSString *subtitle = [store subtitleForChat:_chat];
    if (!subtitle.length) subtitle = _chat.kind == MGChatKindChannel ? MGL(@"канал") : (_chat.kind == MGChatKindGroup ? MGL(@"группа") : @"");
    NSTextField *sub = MGLabel(subtitle, [NSFont systemFontOfSize:12], [NSColor colorWithCalibratedWhite:0.45 alpha:1], NSLeftTextAlignment);
    CGFloat subH = MGHeightFor(sub, W - 116);
    CGFloat ny = y + MAX(0, (70 - nameH - subH - 2) / 2);
    [placed addObject:@[name, @(ny), @(nameH)]];
    sub.frame = NSMakeRect(100, 0, W - 116, subH);
    [placed addObject:@[sub, @(ny + nameH + 2), @(subH)]];
    y += 70 + 14;

    NSArray *rows = [self rows];
    if (rows.count) {
        NSBox *sep = [[NSBox alloc] initWithFrame:NSMakeRect(16, 0, W - 32, 1)];
        sep.boxType = NSBoxSeparator;
        [placed addObject:@[sep, @(y), @1]];
        y += 12;
    }
    for (NSArray *row in rows) {
        NSTextField *l = MGLabel([row objectAtIndex:0], [NSFont systemFontOfSize:11], [NSColor colorWithCalibratedWhite:0.5 alpha:1], NSRightTextAlignment);
        l.selectable = NO;
        NSString *value = [row objectAtIndex:1];
        NSTextField *val = MGLabel(value, [NSFont systemFontOfSize:12], [NSColor controlTextColor], NSLeftTextAlignment);
        if (row.count > 2) {
            NSURL *url = [NSURL URLWithString:[row objectAtIndex:2]];
            if (url) {
                val.allowsEditingTextAttributes = YES;
                val.attributedStringValue = [[NSAttributedString alloc] initWithString:value attributes:@{
                    NSLinkAttributeName: url, NSFontAttributeName: [NSFont systemFontOfSize:12],
                    NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.15 green:0.4 blue:0.8 alpha:1]}];
            }
        } else {
            // Ссылки в описании — кликабельными
            NSMutableAttributedString *as = [[NSMutableAttributedString alloc] initWithString:value
                attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12], NSForegroundColorAttributeName: [NSColor controlTextColor]}];
            NSDataDetector *det = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:NULL];
            for (NSTextCheckingResult *m in [det matchesInString:value options:0 range:NSMakeRange(0, value.length)])
                if (m.URL) [as addAttribute:NSLinkAttributeName value:m.URL range:m.range];
            val.allowsEditingTextAttributes = YES;
            val.attributedStringValue = as;
        }
        CGFloat h = MAX(16, MGHeightFor(val, valueW));
        l.frame = NSMakeRect(20, 0, labelW, 16);
        val.frame = NSMakeRect(valueX, 0, valueW, h);
        [placed addObject:@[l, @(y + 1), @16]];
        [placed addObject:@[val, @(y), @(h)]];
        y += h + 8;
    }

    // Кнопка звука — для групп и каналов (и личных чатов тоже: стандартное действие)
    NSButton *mute = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 220, 30)];
    mute.bezelStyle = NSRoundedBezelStyle;
    mute.title = [store isChatMuted:_chat] ? MGL(@"Включить уведомления") : MGL(@"Выключить уведомления");
    mute.target = self; mute.action = @selector(toggleMute:);
    [mute sizeToFit];
    NSRect mf = mute.frame;
    mf.size.width = MAX(mf.size.width + 20, 200);
    mf.origin.x = floor((W - mf.size.width) / 2);
    mute.frame = mf;
    y += 4;
    [placed addObject:@[mute, @(y), @(mf.size.height)]];
    y += mf.size.height + 14;

    // Переводим «сверху вниз» в координаты обычного (не перевёрнутого) NSView
    [v setFrameSize:NSMakeSize(W, y)];
    for (NSArray *p in placed) {
        NSView *sv = [p objectAtIndex:0];
        CGFloat top = [[p objectAtIndex:1] doubleValue], h = [[p objectAtIndex:2] doubleValue];
        NSRect f = sv.frame;
        f.origin.y = y - top - h;
        f.size.height = h;
        sv.frame = f;
        [v addSubview:sv];
    }
    _popover.contentSize = v.frame.size;
    // После смены размера окно поповера надо перерисовать целиком, иначе новая область «просвечивает»
    [v setNeedsDisplay:YES];
    NSView *content = [[v window] contentView];
    NSView *frameView = [content superview] ?: content;
    [frameView setNeedsDisplay:YES];
    [[v window] invalidateShadow];
}

- (void)toggleMute:(id)sender {
    MGStore *store = [MGStore shared];
    [store setChat:_chat muted:![store isChatMuted:_chat]];
    [_popover close];
}

@end
