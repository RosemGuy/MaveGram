//
//  MGPicker.m — панель эмодзи и стикеров.
//  Набор эмодзи — Unicode 6.1: именно его рисует Apple Color Emoji в 10.8/10.9.
//

#import "MGPicker.h"
#import "MGTDClient.h"
#import "MGStore.h"
#import "MGImageCache.h"
#import "MGModels.h"
#import "MGUtil.h"

static NSString *const kRecentEmojiKey = @"RecentEmoji";

static NSArray *MGEmojiCategories(void) {
    static NSArray *cats;
    if (cats) return cats;
    NSArray *raw = @[
        @[@"😀", MGL(@"Смайлы и люди"),
          @"😀 😄 😃 😊 ☺ 😉 😍 😘 😚 😗 😙 😜 😝 😛 😳 😁 😔 😌 😒 😞 😣 😢 😂 😭 😪 😥 😰 😅 😓 😩 😫 😨 😱 😠 😡 😤 😖 😆 😋 😷 😎 😴 😵 😲 😟 😦 😧 😈 👿 😮 😬 😐 😕 😯 😶 😇 😏 😑 😺 😸 😻 😽 😼 🙀 😿 😹 😾 🙈 🙉 🙊 💀 👽 💩 👹 👺 👶 👦 👧 👨 👩 👴 👵 👱 👲 👳 👮 👷 💂 👼 👸 👰 🙆 🙅 💁 🙋 💆 💇 🙎 🙍 🙇 🚶 🏃 💃 👫 👪 👬 👭 💏 💑 👯 👍 👎 👌 👊 ✊ ✌ 👋 ✋ 👐 👆 👇 👉 👈 🙌 🙏 ☝ 👏 💪 💅 👂 👀 👃 👅 👄 💋 👣 🎩 👑 👒 👟 👞 👡 👠 👢 👕 👔 👚 👗 👖 👘 👙 💼 👜 👝 👛 👓 🎀 🌂 💄 💍 💎"],
        @[@"❤", MGL(@"Сердца и символы"),
          @"❤ 💛 💙 💜 💚 💔 💕 💞 💓 💗 💖 💘 💝 💟 💌 💯 🔥 ✨ 🌟 💫 💥 💢 💦 💧 💤 💨 💬 💭 ⭕ ❌ ⛔ 🚫 ❗ ❓ ‼ ⁉ ⚠ ♻ ✅ ❎ ✔ ☑ 🔞 📵 🚭 💲 💱 © ® ™ 🆗 🆒 🆕 🆓 🆙 🆘 ⬆ ⬇ ⬅ ➡ ↗ ↖ ↘ ↙ ↔ ↕ 🔄 ◀ ▶ 🔼 🔽 ↩ ↪ ⏪ ⏩ ⏫ ⏬ 🔀 🔁 🔂 ♈ ♉ ♊ ♋ ♌ ♍ ♎ ♏ ♐ ♑ ♒ ♓ ⛎ 🔯 🔴 🔵 ⚫ ⚪ 🔶 🔷 🔸 🔹 🔺 🔻 ⬛ ⬜ ◼ ◻ ▪ ▫ 🔘 🔲 🔳"],
        @[@"🐻", MGL(@"Животные и природа"),
          @"🐶 🐺 🐱 🐭 🐹 🐰 🐸 🐯 🐨 🐻 🐷 🐽 🐮 🐗 🐵 🐒 🐴 🐑 🐘 🐼 🐧 🐦 🐤 🐥 🐣 🐔 🐍 🐢 🐛 🐝 🐜 🐞 🐌 🐙 🐚 🐠 🐟 🐬 🐳 🐋 🐄 🐏 🐀 🐃 🐅 🐇 🐉 🐎 🐐 🐓 🐕 🐖 🐁 🐂 🐲 🐡 🐊 🐫 🐪 🐆 🐈 🐩 🐾 💐 🌸 🌷 🍀 🌹 🌻 🌺 🍁 🍃 🍂 🌿 🌾 🍄 🌵 🌴 🌲 🌳 🌰 🌱 🌼 🌞 🌝 🌚 🌑 🌓 🌕 🌗 🌙 🌍 🌏 🌋 🌌 🌠 ⭐ ☀ ⛅ ☁ ⚡ ☔ ❄ ⛄ 🌀 🌁 🌈 🌊"],
        @[@"🍔", MGL(@"Еда и напитки"),
          @"🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🍈 🍒 🍑 🍍 🍅 🍆 🌽 🍠 🍞 🍳 🍗 🍖 🍔 🍟 🍕 🍝 🍛 🍤 🍱 🍣 🍥 🍙 🍘 🍚 🍜 🍲 🍢 🍡 🍩 🍮 🍦 🍨 🍧 🎂 🍰 🍪 🍫 🍬 🍭 🍯 🍼 ☕ 🍵 🍶 🍺 🍻 🍸 🍹 🍷 🍴"],
        @[@"⚽", MGL(@"Занятия и праздники"),
          @"⚽ ⚾ 🏀 🏈 🏉 🎾 🎱 🎳 ⛳ 🚴 🚵 🏁 🏇 🏆 🎿 🏂 🏊 🏄 🎣 🎯 🎮 🎲 🎷 🎸 🎺 🎻 🎹 🎼 🎵 🎶 🎤 🎧 🎬 🎨 🎭 🎪 🎫 🎴 🀄 🃏 🎰 🎁 🎉 🎊 🎈 🎄 🎅 🎃 👻 🎆 🎇 🎍 🎎 🎏 🎐 🎑 🎋 🎌 🎒 🎓"],
        @[@"🚗", MGL(@"Путешествия и места"),
          @"🚗 🚕 🚙 🚌 🚎 🚓 🚑 🚒 🚐 🚚 🚛 🚜 🚲 🚨 🚔 🚍 🚘 🚖 🚡 🚠 🚟 🚃 🚋 🚝 🚄 🚅 🚈 🚞 🚂 🚆 🚇 🚊 🚉 🚁 ✈ 💺 🚀 ⛵ 🚤 🚣 🚢 ⚓ ⛽ 🚧 🚦 🚥 🚏 🏠 🏡 🏫 🏢 🏣 🏥 🏦 🏪 🏩 🏨 💒 ⛪ 🏬 🏤 🌇 🌆 🏯 🏰 ⛺ 🏭 🗼 🗾 🗻 🌄 🌅 🌃 🗽 🌉 🎠 🎡 ⛲ 🎢 🗿 📍 🚩"],
        @[@"💡", MGL(@"Предметы"),
          @"⌚ 📱 📲 💻 📷 📹 🎥 📺 📻 ☎ 📞 📟 📠 💽 💾 💿 📀 📼 🔋 🔌 💡 🔦 💸 💵 💴 💶 💷 💰 💳 🔧 🔨 🔩 🔪 🔫 💣 🔮 💊 💉 🔬 🔭 🚪 🚽 🚿 🛀 🛁 🔑 🔒 🔓 🔐 📦 📫 📪 📬 📭 📮 📜 📃 📄 📑 📊 📈 📉 📅 📆 📇 📋 📁 📂 ✂ 📌 📎 ✒ ✏ 📏 📐 📕 📗 📘 📙 📓 📔 📒 📚 📖 🔖 🔍 🔎 ✉ 📧 📨 📩 📤 📥 🔔 🔕 📢 📣 ⏰ ⏳ ⌛"],
    ];
    NSMutableArray *out = [NSMutableArray array];
    for (NSArray *c in raw) {
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *e in [[c objectAtIndex:2] componentsSeparatedByString:@" "]) {
            if (!e.length) continue;
            // Символы из старых блоков без U+FE0F рисуются чёрно-белыми
            unichar u = [e characterAtIndex:0];
            [items addObject:(e.length == 1 && u < 0x3000) ? [e stringByAppendingString:@"️"] : e];
        }
        [out addObject:@{@"icon": [c objectAtIndex:0], @"title": [c objectAtIndex:1], @"items": items}];
    }
    cats = out;
    return cats;
}

#pragma mark - Grid

typedef enum { MGGridEmoji, MGGridStickers } MGGridKind;

@interface MGPickerGrid : NSView
@property (nonatomic) MGGridKind kind;
@property (nonatomic, strong) NSArray *sections;   // @{@"title", @"items"}
@property (nonatomic, copy) void (^onPick)(id item);
- (CGFloat)offsetOfSection:(NSUInteger)i;
- (void)relayout;
@end

@implementation MGPickerGrid {
    NSInteger _hover;        // плоский индекс элемента под мышью
    NSTrackingArea *_track;
    NSMutableSet *_requested;
}

static const CGFloat kHeaderH = 24, kPad = 8;

- (BOOL)isFlipped { return YES; }

- (CGFloat)cell { return self.kind == MGGridEmoji ? 34 : 74; }

- (NSInteger)columns {
    return MAX(1, (NSInteger)floor((self.bounds.size.width - 2 * kPad) / [self cell]));
}

- (CGFloat)heightOfSection:(NSArray *)items {
    NSInteger rows = (items.count + [self columns] - 1) / [self columns];
    return kHeaderH + rows * [self cell] + 4;
}

- (CGFloat)offsetOfSection:(NSUInteger)i {
    CGFloat y = 2;
    for (NSUInteger k = 0; k < i && k < self.sections.count; k++)
        y += [self heightOfSection:[[self.sections objectAtIndex:k] objectForKey:@"items"]];
    return y;
}

- (void)relayout {
    CGFloat h = [self offsetOfSection:self.sections.count] + kPad;
    NSScrollView *sv = self.enclosingScrollView;
    CGFloat minH = sv ? sv.contentSize.height : 0;
    [self setFrameSize:NSMakeSize(sv ? sv.contentSize.width : self.frame.size.width, MAX(h, minH))];
    [self setNeedsDisplay:YES];
}

- (void)setSections:(NSArray *)sections {
    _sections = sections;
    _hover = -1;
    [self relayout];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_track) [self removeTrackingArea:_track];
    _track = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                          options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                                  NSTrackingActiveAlways | NSTrackingInVisibleRect
                                            owner:self userInfo:nil];
    [self addTrackingArea:_track];
}

// Находит элемент по точке: возвращает плоский индекс или -1
- (NSInteger)indexAtPoint:(NSPoint)p item:(id *)outItem {
    CGFloat c = [self cell];
    NSInteger cols = [self columns], flat = 0;
    CGFloat y = 2;
    for (NSDictionary *s in self.sections) {
        NSArray *items = [s objectForKey:@"items"];
        CGFloat h = [self heightOfSection:items];
        if (p.y >= y + kHeaderH && p.y < y + h) {
            NSInteger row = (NSInteger)floor((p.y - y - kHeaderH) / c);
            NSInteger col = (NSInteger)floor((p.x - kPad) / c);
            NSInteger i = row * cols + col;
            if (col >= 0 && col < cols && i >= 0 && i < (NSInteger)items.count) {
                if (outItem) *outItem = [items objectAtIndex:i];
                return flat + i;
            }
            return -1;
        }
        y += h;
        flat += items.count;
    }
    return -1;
}

- (void)mouseMoved:(NSEvent *)e {
    NSInteger i = [self indexAtPoint:[self convertPoint:e.locationInWindow fromView:nil] item:NULL];
    if (i != _hover) { _hover = i; [self setNeedsDisplay:YES]; }
}

- (void)mouseExited:(NSEvent *)e { _hover = -1; [self setNeedsDisplay:YES]; }

- (void)mouseUp:(NSEvent *)e {
    id item = nil;
    if ([self indexAtPoint:[self convertPoint:e.locationInWindow fromView:nil] item:&item] >= 0 && item && self.onPick)
        self.onPick(item);
}

- (void)drawSticker:(NSDictionary *)st inRect:(NSRect)r {
    MGStore *store = [MGStore shared];
    MGImageCache *cache = [MGImageCache shared];
    NSDictionary *file = MGStickerImageFile(st);
    NSImage *img = nil;
    if (file) {
        NSString *path = [store localPathForFile:file];
        img = path ? [cache cachedImageForPath:path pointSize:64] : nil;
        if (!img) {
            if (!_requested) _requested = [NSMutableSet set];
            NSNumber *fid = @(MGInt(file, @"id"));
            if (![_requested containsObject:fid]) {
                [_requested addObject:fid];
                [store fetchFile:file priority:1 completion:^(NSString *p) {
                    [cache loadImageAtPath:p pointSize:64 completion:^(NSImage *im) {
                        if (im) [self setNeedsDisplay:YES];
                    }];
                }];
            }
        }
    }
    NSRect ir = NSInsetRect(r, 5, 5);
    if (img) {
        NSSize is = img.size;
        CGFloat s = MIN(ir.size.width / MAX(1, is.width), ir.size.height / MAX(1, is.height));
        NSRect dst = NSMakeRect(NSMidX(ir) - is.width * s / 2, NSMidY(ir) - is.height * s / 2, is.width * s, is.height * s);
        [img drawInRect:dst fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
    } else {
        // Нечем показать картинку — показываем эмодзи стикера
        NSString *e = MGStr(st, @"emoji").length ? MGStr(st, @"emoji") : @"🖼";
        NSDictionary *a = @{NSFontAttributeName: [NSFont systemFontOfSize:34]};
        NSSize s = [e sizeWithAttributes:a];
        [e drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:a];
    }
}

- (void)drawRect:(NSRect)dirty {
    [[NSColor whiteColor] setFill];
    NSRectFill(dirty);
    CGFloat c = [self cell];
    NSInteger cols = [self columns], flat = 0;
    CGFloat y = 2;
    NSDictionary *hAttrs = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:11],
                             NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.5 alpha:1]};
    NSDictionary *eAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:24]};
    for (NSDictionary *s in self.sections) {
        NSArray *items = [s objectForKey:@"items"];
        CGFloat h = [self heightOfSection:items];
        if (y > NSMaxY(dirty)) break;
        if (y + h >= NSMinY(dirty)) {
            [[[s objectForKey:@"title"] uppercaseString] drawAtPoint:NSMakePoint(kPad + 2, y + 6) withAttributes:hAttrs];
            for (NSUInteger i = 0; i < items.count; i++) {
                NSRect r = NSMakeRect(kPad + (i % cols) * c, y + kHeaderH + (i / cols) * c, c, c);
                if (!NSIntersectsRect(r, dirty)) continue;
                if ((NSInteger)(flat + i) == _hover) {
                    [[NSColor colorWithCalibratedRed:0.85 green:0.9 blue:0.98 alpha:1] setFill];
                    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 1, 1) xRadius:6 yRadius:6] fill];
                }
                id item = [items objectAtIndex:i];
                if (self.kind == MGGridEmoji) {
                    NSSize es = [item sizeWithAttributes:eAttrs];
                    [item drawAtPoint:NSMakePoint(floor(NSMidX(r) - es.width / 2), floor(NSMidY(r) - es.height / 2)) withAttributes:eAttrs];
                } else {
                    [self drawSticker:item inRect:r];
                }
            }
        }
        y += h;
        flat += items.count;
    }
}

@end

#pragma mark - Controller

// Стикеры кэшируются на время работы приложения (обновляются раз в 10 минут)
static NSMutableArray *gStickerSections;
static NSTimeInterval gStickersLoadedAt;

@implementation MGPickerViewController {
    NSSegmentedControl *_mode, *_cats;
    NSScrollView *_scroll;
    MGPickerGrid *_grid;
    NSTextField *_note;
    BOOL _loadingStickers;
}

- (void)loadView {
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 356, 360)];

    _mode = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(88, 326, 180, 24)];
    _mode.segmentCount = 2;
    [_mode setLabel:MGL(@"Эмодзи") forSegment:0];
    [_mode setLabel:MGL(@"Стикеры") forSegment:1];
    [_mode setWidth:88 forSegment:0];
    [_mode setWidth:88 forSegment:1];
    _mode.selectedSegment = 0;
    _mode.target = self; _mode.action = @selector(modeChanged:);
    [v addSubview:_mode];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 40, 356, 278)];
    _scroll.hasVerticalScroller = YES;
    _scroll.borderType = NSNoBorder;
    _scroll.drawsBackground = YES;
    _scroll.backgroundColor = [NSColor whiteColor];
    _grid = [[MGPickerGrid alloc] initWithFrame:NSMakeRect(0, 0, _scroll.contentSize.width, 100)];
    __unsafe_unretained MGPickerViewController *weakSelf = self;
    _grid.onPick = ^(id item) { [weakSelf picked:item]; };
    _scroll.documentView = _grid;
    [v addSubview:_scroll];

    // Разделители сверху и снизу области прокрутки
    NSBox *l1 = [[NSBox alloc] initWithFrame:NSMakeRect(0, 318, 356, 1)];
    l1.boxType = NSBoxSeparator;
    [v addSubview:l1];
    NSBox *l2 = [[NSBox alloc] initWithFrame:NSMakeRect(0, 39, 356, 1)];
    l2.boxType = NSBoxSeparator;
    [v addSubview:l2];

    NSArray *cats = MGEmojiCategories();
    _cats = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(8, 8, 340, 24)];
    _cats.segmentCount = cats.count + 1;
    [[_cats cell] setTrackingMode:NSSegmentSwitchTrackingMomentary];
    [_cats setLabel:@"🕘" forSegment:0];
    [_cats setWidth:38 forSegment:0];
    for (NSUInteger i = 0; i < cats.count; i++) {
        [_cats setLabel:[[cats objectAtIndex:i] objectForKey:@"icon"] forSegment:i + 1];
        [_cats setWidth:38 forSegment:i + 1];
        [[_cats cell] setToolTip:[[cats objectAtIndex:i] objectForKey:@"title"] forSegment:i + 1];
    }
    [[_cats cell] setToolTip:MGL(@"Недавние") forSegment:0];
    _cats.target = self; _cats.action = @selector(categoryClicked:);
    [v addSubview:_cats];

    _note = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 10, 336, 20)];
    _note.bezeled = NO; _note.drawsBackground = NO; _note.editable = NO; _note.selectable = NO;
    _note.alignment = NSCenterTextAlignment;
    _note.font = [NSFont systemFontOfSize:11];
    _note.textColor = [NSColor colorWithCalibratedWhite:0.45 alpha:1];
    _note.hidden = YES;
    [v addSubview:_note];

    self.view = v;
    [self showEmoji];
}

- (void)viewWillAppearInPopover {
    if (_mode.selectedSegment == 0) [self showEmoji];
}

#pragma mark Emoji

- (NSArray *)recentEmoji {
    NSArray *r = [[NSUserDefaults standardUserDefaults] arrayForKey:kRecentEmojiKey];
    return r.count ? r : @[@"😂", @"😍", @"👍", @"❤️", @"😊", @"😭", @"🔥", @"😘", @"👌", @"😁", @"🙏", @"😎"];
}

- (void)showEmoji {
    _grid.kind = MGGridEmoji;
    NSMutableArray *sections = [NSMutableArray arrayWithObject:@{@"title": MGL(@"Недавние"), @"items": [self recentEmoji]}];
    [sections addObjectsFromArray:MGEmojiCategories()];
    _grid.sections = sections;
    _cats.hidden = NO;
    _note.hidden = YES;
}

- (void)categoryClicked:(id)sender {
    NSInteger i = _cats.selectedSegment;
    CGFloat y = [_grid offsetOfSection:(NSUInteger)MAX(0, i)];
    CGFloat maxY = MAX(0, _grid.frame.size.height - _scroll.contentSize.height);
    [[_scroll contentView] scrollToPoint:NSMakePoint(0, MIN(y, maxY))];
    [_scroll reflectScrolledClipView:[_scroll contentView]];
}

- (void)rememberEmoji:(NSString *)e {
    NSMutableArray *r = [[[NSUserDefaults standardUserDefaults] arrayForKey:kRecentEmojiKey] mutableCopy] ?: [NSMutableArray array];
    [r removeObject:e];
    [r insertObject:e atIndex:0];
    while (r.count > 27) [r removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:r forKey:kRecentEmojiKey];
}

#pragma mark Stickers

- (void)modeChanged:(id)sender {
    if (_mode.selectedSegment == 0) { [self showEmoji]; [_grid scrollPoint:NSZeroPoint]; return; }
    _grid.kind = MGGridStickers;
    _cats.hidden = YES;
    _note.hidden = NO;
    _note.stringValue = [MGImageCache canDecodeWebP] ? @"" : MGL(@"Картинки стикеров недоступны — нет декодера WebP");
    _grid.sections = [gStickerSections copy] ?: @[];
    [_grid scrollPoint:NSZeroPoint];
    if (!gStickerSections || [NSDate timeIntervalSinceReferenceDate] - gStickersLoadedAt > 600) [self loadStickers];
}

- (void)stickersUpdated {
    if (_mode.selectedSegment == 1) _grid.sections = [gStickerSections copy];
}

- (void)loadStickers {
    if (_loadingStickers) return;
    _loadingStickers = YES;
    if (_mode.selectedSegment == 1 && !gStickerSections.count) _note.stringValue = MGL(@"Загрузка стикеров…");
    NSMutableArray *sections = [NSMutableArray array];
    MGTDClient *td = [MGTDClient shared];
    [td send:@{@"@type": @"getRecentStickers", @"is_attached": @NO} handler:^(NSDictionary *r) {
        NSArray *recent = MGArray(r, @"stickers");
        if (recent.count) [sections addObject:@{@"title": MGL(@"Недавние"), @"items": [recent subarrayWithRange:NSMakeRange(0, MIN(recent.count, 20))]}];
        [td send:@{@"@type": @"getInstalledStickerSets", @"sticker_type": @{@"@type": @"stickerTypeRegular"}}
         handler:^(NSDictionary *sets) {
            NSArray *infos = MGArray(sets, @"sets");
            // На слабых Mac не грузим сотни наборов
            NSUInteger limit = MGIsLowMemoryMac() ? 25 : 60;
            infos = [infos subarrayWithRange:NSMakeRange(0, MIN(infos.count, limit))];
            [self loadSets:infos index:0 into:sections];
        }];
    }];
}

- (void)loadSets:(NSArray *)infos index:(NSUInteger)i into:(NSMutableArray *)sections {
    if (i >= infos.count) {
        gStickerSections = sections;
        gStickersLoadedAt = [NSDate timeIntervalSinceReferenceDate];
        _loadingStickers = NO;
        if (_mode.selectedSegment == 1) {
            _note.stringValue = !sections.count ? MGL(@"Нет установленных стикеров")
                              : ([MGImageCache canDecodeWebP] ? @"" : MGL(@"Картинки стикеров недоступны — нет декодера WebP"));
        }
        [self stickersUpdated];
        return;
    }
    NSDictionary *info = [infos objectAtIndex:i];
    [[MGTDClient shared] send:@{@"@type": @"getStickerSet", @"set_id": @(MGLong(info, @"id"))} handler:^(NSDictionary *set) {
        NSArray *stickers = MGArray(set, @"stickers");
        if (stickers.count) [sections addObject:@{@"title": MGStr(set, @"title") ?: @"", @"items": stickers}];
        // Первые наборы показываем сразу, не дожидаясь остальных
        if (i == 2 || (i == infos.count - 1)) { gStickerSections = sections; [self stickersUpdated]; }
        [self loadSets:infos index:i + 1 into:sections];
    }];
}

#pragma mark Pick

- (void)picked:(id)item {
    if ([item isKindOfClass:[NSString class]]) {
        [self rememberEmoji:item];
        if (self.onEmoji) self.onEmoji(item);
    } else if ([item isKindOfClass:[NSDictionary class]]) {
        if (self.onSticker) self.onSticker(item);
    }
}

@end
