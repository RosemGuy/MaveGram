//
//  MGMainWindowController.m — главное окно по образцу Mail/Finder 10.8–10.9:
//  боковая панель (source list) | список чатов | переписка.
//

#import "MGMainWindowController.h"
#import "MGChatViewController.h"
#import "MGCells.h"
#import "MGStore.h"
#import "MGTheme.h"
#import "MGUtil.h"

typedef enum {
    MGFilterAll,
    MGFilterPrivate,
    MGFilterGroups,
    MGFilterChannels,
    MGFilterUnread,
    MGFilterCount
} MGFilter;

static BOOL MGChatMatches(MGChat *c, MGFilter f) {
    switch (f) {
        case MGFilterAll: return YES;
        case MGFilterPrivate: return c.kind == MGChatKindPrivate || c.kind == MGChatKindSecret;
        case MGFilterGroups: return c.kind == MGChatKindGroup;
        case MGFilterChannels: return c.kind == MGChatKindChannel;
        case MGFilterUnread: return c.unreadCount > 0 || c.markedUnread || c.mentionCount > 0;
        default: return YES;
    }
}

static NSString *MGFilterTitle(MGFilter f) {
    switch (f) {
        case MGFilterAll: return MGL(@"Все чаты");
        case MGFilterPrivate: return MGL(@"Личные");
        case MGFilterGroups: return MGL(@"Группы");
        case MGFilterChannels: return MGL(@"Каналы");
        case MGFilterUnread: return MGL(@"Непрочитанные");
        default: return @"";
    }
}

// Все иконки панели — монохромные маски, как в боковой панели Finder 10.9;
// тонирует их ячейка одинаково для всех строк
static NSImage *MGGlyphMask(MGGlyph g) {
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(18, 18)];
    [img lockFocus];
    MGThemeDrawGlyph(g, NSMakeRect(1, 1, 16, 16), [NSColor blackColor]);
    [img unlockFocus];
    return img;
}

static NSImage *MGFilterIcon(MGFilter f) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSImage *img = [cache objectForKey:@(f)];
    if (img) return img;
    switch (f) {
        case MGFilterAll: img = MGGlyphMask(MGGlyphChats); break;
        case MGFilterPrivate: img = MGGlyphMask(MGGlyphPerson); break;
        case MGFilterGroups: img = MGGlyphMask(MGGlyphGroup); break;
        case MGFilterChannels: img = MGGlyphMask(MGGlyphChannel); break;
        default: img = MGGlyphMask(MGGlyphUnread); break;
    }
    [cache setObject:img forKey:@(f)];
    return img;
}

static NSImage *MGFolderIcon(BOOL archive) {
    NSImage *img = MGSystemIcon(archive ? @"SidebarDocumentsFolder" : @"SidebarGenericFolder");
    return img ?: MGGlyphMask(MGGlyphChats);
}

// Эмодзи в названиях папок рядом с монохромными иконками смотрятся пёстро — убираем
static NSString *MGStripEmoji(NSString *s) {
    NSMutableString *out = [NSMutableString string];
    [s enumerateSubstringsInRange:NSMakeRange(0, s.length) options:NSStringEnumerationByComposedCharacterSequences
                       usingBlock:^(NSString *ch, NSRange r, NSRange er, BOOL *stop) {
        unichar c = [ch characterAtIndex:0];
        BOOL emoji = CFStringIsSurrogateHighCharacter(c) || (c >= 0x2600 && c <= 0x27BF) || (c >= 0x2B00 && c <= 0x2BFF)
                  || c == 0xFE0F || c == 0x200D || (c >= 0x2190 && c <= 0x21FF && ch.length > 1);
        if (!emoji) [out appendString:ch];
    }];
    NSString *t = [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return t.length ? t : s;
}

// Маска, залитая цветом, с тиснением
static void MGDrawTemplate(NSImage *mask, NSRect r, BOOL selected) {
    if (!mask) return;
    NSImage *tinted = [[NSImage alloc] initWithSize:r.size];
    [tinted lockFocus];
    [mask drawInRect:NSMakeRect(0, 0, r.size.width, r.size.height) fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1];
    [(selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedRed:0.42 green:0.48 blue:0.56 alpha:1]) set];
    NSRectFillUsingOperation(NSMakeRect(0, 0, r.size.width, r.size.height), NSCompositeSourceIn);
    [tinted unlockFocus];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = selected ? [NSColor colorWithCalibratedWhite:0 alpha:0.35] : [NSColor colorWithCalibratedWhite:1 alpha:0.8];
    sh.shadowOffset = NSMakeSize(0, -1);
    sh.shadowBlurRadius = 0;
    [sh set];
    [tinted drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
}

#pragma mark - Sidebar cell

@interface MGSidebarCell : NSTableCellView
@property (nonatomic, copy) NSString *badge;
@property (nonatomic, strong) NSImage *icon;
@property (nonatomic) BOOL header;
@end

@implementation MGSidebarCell

- (id)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f])) {
        NSTextField *tf = [[NSTextField alloc] initWithFrame:NSMakeRect(29, 3, f.size.width - 64, 17)];
        tf.bezeled = NO; tf.drawsBackground = NO; tf.editable = NO; tf.selectable = NO;
        tf.autoresizingMask = NSViewWidthSizable;
        [[tf cell] setLineBreakMode:NSLineBreakByTruncatingTail];
        [self addSubview:tf];
        self.textField = tf;
    }
    return self;
}

- (void)setHeader:(BOOL)header {
    _header = header;
    NSRect tf = self.textField.frame;
    tf.origin.x = header ? 6 : 29;
    self.textField.frame = tf;
    [self layoutText];
    self.textField.font = header ? [NSFont boldSystemFontOfSize:11] : [NSFont systemFontOfSize:13];
    self.textField.textColor = header ? [NSColor colorWithCalibratedRed:0.44 green:0.49 blue:0.55 alpha:1] : [NSColor controlTextColor];
}

- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    if (!self.header) {
        BOOL dark = style == NSBackgroundStyleDark;
        self.textField.textColor = dark ? [NSColor whiteColor] : [NSColor controlTextColor];
        self.textField.font = dark ? [NSFont boldSystemFontOfSize:13] : [NSFont systemFontOfSize:13];
    }
    [self setNeedsDisplay:YES];
}

// Текст не должен залезать под счётчик
- (void)layoutText {
    CGFloat bw = (self.header || !self.badge.length) ? 0 : MGAquaBadgeWidth(self.badge) + 10;
    NSRect tf = self.textField.frame;
    tf.size.width = MAX(20, self.bounds.size.width - tf.origin.x - bw - 6);
    self.textField.frame = tf;
}

- (void)setBadge:(NSString *)badge {
    _badge = [badge copy];
    [self layoutText];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutText];
}

- (void)drawRect:(NSRect)dirty {
    if (self.header) return;
    BOOL sel = self.backgroundStyle == NSBackgroundStyleDark;
    MGDrawTemplate(self.icon, NSMakeRect(7, floor((self.bounds.size.height - 16) / 2), 16, 16), sel);
    if (!self.badge.length) return;
    CGFloat w = MGAquaBadgeWidth(self.badge);
    NSRect r = NSMakeRect(self.bounds.size.width - w - 8, floor((self.bounds.size.height - 16) / 2), w, 16);
    MGAquaBadge(r, self.badge, NO, self.backgroundStyle == NSBackgroundStyleDark);
}

@end

#pragma mark - Bars

// Серая полоса: сверху над списком (с поиском) или снизу под боковой панелью
@interface MGBarView : NSView
@property (nonatomic) BOOL top;
@end

@implementation MGBarView
- (void)drawRect:(NSRect)dirty {
    MGAquaBar(self.bounds, [self.window isMainWindow], !self.top, self.top);
}
@end

@interface MGSplitView : NSSplitView
@end

@implementation MGSplitView
- (NSColor *)dividerColor { return [NSColor colorWithCalibratedWhite:0.62 alpha:1]; }
@end

#pragma mark - Controller

@interface MGMainWindowController () <NSWindowDelegate, NSSplitViewDelegate, NSTableViewDataSource,
                                      NSTableViewDelegate, NSTextFieldDelegate>
@end

@implementation MGMainWindowController {
    MGSplitView *_split;
    NSView *_sidePanel;
    NSTableView *_side;
    NSArray *_sideItems;       // @{type: header|filter|list, …}
    NSArray *_sideBadges;      // по индексу _sideItems
    MGFilter _filter;
    NSString *_listKey;        // выбрана папка/архив (иначе — фильтр по основному списку)
    NSView *_listPanel;
    MGBarView *_searchBar;
    NSSearchField *_search;
    NSScrollView *_listScroll;
    NSTableView *_list;
    MGChatViewController *_chatController;
    NSArray *_rows;            // MGChat
    long long _selectedChatId;
    BOOL _ignoreSelection;
}

- (id)init {
    NSUInteger style = NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1080, 680) styleMask:style
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"MaveGram";
    w.minSize = NSMakeSize(820, 460);
    w.releasedWhenClosed = NO;
    w.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    if ((self = [super initWithWindow:w])) {
        w.delegate = self;
        [self buildContent];
        [w center];
        [w setFrameAutosaveName:@"MainWindow3"];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(reloadList) name:MGChatListChangedNotification object:nil];
        [nc addObserver:self selector:@selector(openChatRequest:) name:MGOpenChatRequestNotification object:nil];
        [nc addObserver:self selector:@selector(updateTitle) name:MGConnectionChangedNotification object:nil];
        [nc addObserver:self selector:@selector(listScrolled:) name:NSViewBoundsDidChangeNotification
                   object:[_listScroll contentView]];
        [nc addObserver:self selector:@selector(onAction:) name:MGChatActionNotification object:nil];
        [nc addObserver:self selector:@selector(foldersChanged:) name:MGChatFoldersChangedNotification object:nil];
        [self reloadList];
        [self updateTitle];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI

- (void)buildContent {
    NSView *content = self.window.contentView;
    NSRect cb = content.bounds;
    CGFloat H = cb.size.height;

    _split = [[MGSplitView alloc] initWithFrame:cb];
    _split.vertical = YES;
    _split.dividerStyle = NSSplitViewDividerStyleThin;
    _split.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _split.delegate = self;

    // --- Боковая панель ---
    CGFloat sideW = 200;
    _sidePanel = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, sideW, H)];
    NSScrollView *ss = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 24, sideW, H - 24)];
    ss.borderType = NSNoBorder;
    ss.hasVerticalScroller = YES;
    ss.autohidesScrollers = YES;
    ss.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _side = [[NSTableView alloc] initWithFrame:ss.bounds];
    NSTableColumn *sc = [[NSTableColumn alloc] initWithIdentifier:@"side"];
    sc.resizingMask = NSTableColumnAutoresizingMask;
    [_side addTableColumn:sc];
    _side.headerView = nil;
    _side.selectionHighlightStyle = NSTableViewSelectionHighlightStyleSourceList;
    _side.rowHeight = 24;
    _side.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    _side.focusRingType = NSFocusRingTypeNone;
    _side.dataSource = self;
    _side.delegate = self;
    ss.documentView = _side;
    [_side sizeLastColumnToFit];
    [_sidePanel addSubview:ss];

    MGBarView *sideBar = [[MGBarView alloc] initWithFrame:NSMakeRect(0, 0, sideW, 24)];
    sideBar.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [_sidePanel addSubview:sideBar];
    // Стандартная кнопка «действие» (шестерёнка) внизу боковой панели
    NSButton *gear = [[NSButton alloc] initWithFrame:NSMakeRect(4, 1, 34, 22)];
    gear.bezelStyle = NSSmallSquareBezelStyle;
    gear.bordered = NO;
    gear.image = [NSImage imageNamed:NSImageNameActionTemplate];
    gear.imagePosition = NSImageOnly;
    gear.target = self; gear.action = @selector(showActionMenu:);
    gear.toolTip = MGL(@"Настройки и оформление");
    [sideBar addSubview:gear];

    // --- Список чатов ---
    CGFloat listW = 300;
    _listPanel = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, listW, H)];
    _searchBar = [[MGBarView alloc] initWithFrame:NSMakeRect(0, H - 34, listW, 34)];
    _searchBar.top = YES;
    _searchBar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    _search = [[NSSearchField alloc] initWithFrame:NSMakeRect(8, 6, listW - 16, 22)];
    _search.autoresizingMask = NSViewWidthSizable;
    [[_search cell] setPlaceholderString:MGL(@"Поиск")];
    _search.delegate = self;
    [_searchBar addSubview:_search];
    [_listPanel addSubview:_searchBar];

    _listScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, listW, H - 34)];
    _listScroll.hasVerticalScroller = YES;
    _listScroll.autohidesScrollers = YES;
    _listScroll.borderType = NSNoBorder;
    _listScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _list = [[NSTableView alloc] initWithFrame:_listScroll.bounds];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"chat"];
    col.resizingMask = NSTableColumnAutoresizingMask;
    col.width = listW;
    [_list addTableColumn:col];
    _list.headerView = nil;
    _list.rowHeight = 66;
    _list.intercellSpacing = NSMakeSize(0, 0);
    _list.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    _list.focusRingType = NSFocusRingTypeNone;
    _list.allowsEmptySelection = YES;
    _list.dataSource = self;
    _list.delegate = self;
    [[_listScroll contentView] setPostsBoundsChangedNotifications:YES];
    _listScroll.documentView = _list;
    [_list sizeLastColumnToFit];   // иначе колонка остаётся шириной 100 px
    [_listPanel addSubview:_listScroll];

    // --- Переписка ---
    _chatController = [MGChatViewController new];
    NSView *right = _chatController.view;
    right.frame = NSMakeRect(0, 0, cb.size.width - sideW - listW - 2, H);

    [_split addSubview:_sidePanel];
    [_split addSubview:_listPanel];
    [_split addSubview:right];
    [content addSubview:_split];
    [_split adjustSubviews];
    [_split setPosition:sideW ofDividerAtIndex:0];
    [_split setPosition:sideW + 1 + listW ofDividerAtIndex:1];
    _split.autosaveName = @"MainSplit4";

    [self rebuildSidebar];
}

// «Все чаты», «Архив» (если в нём что-то есть) и раздел «ПАПКИ» — только если папки есть у пользователя
- (void)rebuildSidebar {
    MGStore *store = [MGStore shared];
    [store loadChatsInList:@"archive"];   // чтобы узнать, есть ли что-то в архиве
    NSMutableArray *items = [NSMutableArray array];
    // Только «Все чаты», архив и папки пользователя (раздела «ЧАТЫ» с фильтрами нет)
    [items addObject:@{@"type": @"filter", @"filter": @(MGFilterAll)}];
    if ([store sortedChatsInList:@"archive"].count || [_listKey isEqualToString:@"archive"])
        [items addObject:@{@"type": @"list", @"key": @"archive", @"title": MGL(@"Архив")}];
    NSArray *folders = store.chatFolders;
    if (folders.count) {
        [items addObject:@{@"type": @"header", @"title": MGL(@"ПАПКИ")}];
        for (NSDictionary *f in folders)
            [items addObject:@{@"type": @"list", @"key": [NSString stringWithFormat:@"f%@", [f objectForKey:@"id"]],
                               @"title": [f objectForKey:@"title"]}];
    }
    BOOL keyStillThere = !_listKey;
    for (NSDictionary *it in items) if ([[it objectForKey:@"key"] isEqualToString:_listKey]) keyStillThere = YES;
    if (!keyStillThere) { _listKey = nil; _filter = MGFilterAll; }
    if ([items isEqualToArray:_sideItems]) return;
    _sideItems = items;
    _sideBadges = nil;
    [_side reloadData];
    [self selectSidebarCurrent];
    [self reloadList];
}

- (void)selectSidebarCurrent {
    for (NSUInteger i = 0; i < _sideItems.count; i++) {
        NSDictionary *it = [_sideItems objectAtIndex:i];
        BOOL match = _listKey ? [[it objectForKey:@"key"] isEqualToString:_listKey]
                              : ([[it objectForKey:@"type"] isEqualToString:@"filter"] && [[it objectForKey:@"filter"] intValue] == _filter);
        if (match) { [_side selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO]; return; }
    }
}

- (void)foldersChanged:(NSNotification *)n { [self rebuildSidebar]; }

- (void)showActionMenu:(NSButton *)sender {
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    [m addItemWithTitle:MGL(@"Настройки…") action:@selector(showPreferences:) keyEquivalent:@""];
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *head = [m addItemWithTitle:MGL(@"Оформление чата") action:nil keyEquivalent:@""];
    [head setEnabled:NO];
    NSArray *names = MGThemeNames();
    for (NSUInteger i = 0; i < names.count; i++) {
        NSMenuItem *it = [m addItemWithTitle:[names objectAtIndex:i] action:@selector(pickTheme:) keyEquivalent:@""];
        it.target = self;
        it.tag = (NSInteger)i;
        it.indentationLevel = 1;
        it.state = ((NSInteger)i == MGThemeIndex()) ? NSOnState : NSOffState;
    }
    [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(sender.bounds) + 2) inView:sender];
}

- (void)pickTheme:(NSMenuItem *)sender { MGThemeSetIndex(sender.tag); }

#pragma mark - Split view

- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)p ofSubviewAt:(NSInteger)i {
    return i == 0 ? 160 : NSMaxX(_sidePanel.frame) + 240;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)p ofSubviewAt:(NSInteger)i {
    if (i == 0) return 260;
    return MIN(NSMaxX(_sidePanel.frame) + 460, sv.bounds.size.width - 380);
}
- (BOOL)splitView:(NSSplitView *)sv shouldAdjustSizeOfSubview:(NSView *)v {
    return v != _listPanel && v != _sidePanel;
}

#pragma mark - List

- (void)reloadList {
    MGStore *store = [MGStore shared];
    NSArray *all = [store sortedChats];
    NSArray *source = _listKey ? [store sortedChatsInList:_listKey] : all;
    NSString *q = [_search.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *rows = [NSMutableArray array];
    int counts[MGFilterCount] = {0};
    for (MGChat *c in all) {
        if (![store isChatMuted:c] && c.unreadCount > 0) {
            for (int f = 0; f < MGFilterCount; f++) if (MGChatMatches(c, (MGFilter)f)) counts[f]++;
        }
    }
    for (MGChat *c in source) {
        if (!_listKey && !MGChatMatches(c, _filter)) continue;
        if (q.length && [c.title rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound)
            continue;
        [rows addObject:c];
    }
    // В боковой панели — число чатов с непрочитанными (без беззвучных)
    NSMutableArray *badges = [NSMutableArray array];
    for (NSDictionary *it in _sideItems) {
        NSString *type = [it objectForKey:@"type"];
        int n = 0;
        if ([type isEqualToString:@"filter"]) n = counts[[[it objectForKey:@"filter"] intValue]];
        else if ([type isEqualToString:@"list"]) {
            for (MGChat *c in [store sortedChatsInList:[it objectForKey:@"key"]])
                if (![store isChatMuted:c] && c.unreadCount > 0) n++;
        }
        [badges addObject:n > 0 ? (n > 999 ? @"999+" : [NSString stringWithFormat:@"%d", n]) : @""];
    }
    if (![badges isEqualToArray:_sideBadges]) {
        _sideBadges = badges;
        for (NSUInteger i = 0; i < _sideItems.count; i++) {
            MGSidebarCell *cell = [_side viewAtColumn:0 row:i makeIfNecessary:NO];
            cell.badge = [badges objectAtIndex:i];
            [cell setNeedsDisplay:YES];
        }
    }
    // Архив мог появиться/опустеть
    BOOL hasArchive = NO;
    for (NSDictionary *it in _sideItems) if ([[it objectForKey:@"key"] isEqualToString:@"archive"]) hasArchive = YES;
    if (hasArchive != ([store sortedChatsInList:@"archive"].count > 0) && ![_listKey isEqualToString:@"archive"])
        [self performSelector:@selector(rebuildSidebar) withObject:nil afterDelay:0];

    _rows = rows;
    _ignoreSelection = YES;
    [_list reloadData];
    NSUInteger idx = NSNotFound;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        if ([[_rows objectAtIndex:i] chatId] == _selectedChatId) { idx = i; break; }
    }
    if (idx != NSNotFound) [_list selectRowIndexes:[NSIndexSet indexSetWithIndex:idx] byExtendingSelection:NO];
    else [_list deselectAll:nil];
    _ignoreSelection = NO;

    int unread = [store totalUnread];
    [[NSApp dockTile] setBadgeLabel:unread > 0 ? [NSString stringWithFormat:@"%d", unread] : nil];
    [self maybeLoadMore];
}

- (void)onAction:(NSNotification *)n {
    long long cid = [n.object longLongValue];
    for (NSUInteger i = 0; i < _rows.count; i++) {
        if ([[_rows objectAtIndex:i] chatId] == cid) {
            [[_list viewAtColumn:0 row:i makeIfNecessary:NO] setNeedsDisplay:YES];
            break;
        }
    }
}

- (void)controlTextDidChange:(NSNotification *)n { [self reloadList]; }

- (void)focusSearch { [self.window makeFirstResponder:_search]; }

- (void)listScrolled:(NSNotification *)n { [self maybeLoadMore]; }

- (void)maybeLoadMore {
    MGStore *store = [MGStore shared];
    if (store.allChatsLoaded && !_listKey) return;
    NSRect vis = [[_listScroll contentView] documentVisibleRect];
    // В отфильтрованных разделах чатов мало — грузим дальше, пока не наберётся экран
    if (NSMaxY(vis) > _list.frame.size.height - 66 * 8 || _rows.count < 12) {
        if (_listKey) [store loadChatsInList:_listKey]; else [store loadMoreChats];
    }
}

#pragma mark - Table data

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv {
    return tv == _side ? (NSInteger)_sideItems.count : (NSInteger)_rows.count;
}

- (BOOL)isHeaderRow:(NSInteger)row {
    return row >= 0 && row < (NSInteger)_sideItems.count && [[[_sideItems objectAtIndex:row] objectForKey:@"type"] isEqualToString:@"header"];
}

- (BOOL)tableView:(NSTableView *)tv isGroupRow:(NSInteger)row { return tv == _side && [self isHeaderRow:row]; }

- (BOOL)tableView:(NSTableView *)tv shouldSelectRow:(NSInteger)row { return !(tv == _side && [self isHeaderRow:row]); }

- (CGFloat)tableView:(NSTableView *)tv heightOfRow:(NSInteger)row {
    if (tv == _side) return [self isHeaderRow:row] ? 30 : 24;
    return 66;
}

- (NSTableRowView *)tableView:(NSTableView *)tv rowViewForRow:(NSInteger)row {
    if (tv == _side) return nil;
    MGChatRowView *rv = [tv makeViewWithIdentifier:@"row" owner:self];
    if (!rv) { rv = [[MGChatRowView alloc] initWithFrame:NSZeroRect]; rv.identifier = @"row"; }
    return rv;
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    if (tv == _side) {
        MGSidebarCell *c = [tv makeViewWithIdentifier:@"side" owner:self];
        if (!c) { c = [[MGSidebarCell alloc] initWithFrame:NSMakeRect(0, 0, tv.bounds.size.width, 24)]; c.identifier = @"side"; }
        NSDictionary *it = [_sideItems objectAtIndex:row];
        NSString *type = [it objectForKey:@"type"];
        c.badge = row < (NSInteger)_sideBadges.count ? [_sideBadges objectAtIndex:row] : nil;
        if ([type isEqualToString:@"header"]) {
            c.icon = nil;
            c.header = YES;
            c.textField.stringValue = [it objectForKey:@"title"];
            c.badge = nil;
        } else if ([type isEqualToString:@"filter"]) {
            MGFilter f = (MGFilter)[[it objectForKey:@"filter"] intValue];
            c.header = NO;
            c.textField.stringValue = MGFilterTitle(f);
            c.icon = MGFilterIcon(f);
        } else {
            BOOL archive = [[it objectForKey:@"key"] isEqualToString:@"archive"];
            c.header = NO;
            c.textField.stringValue = archive ? [it objectForKey:@"title"] : MGStripEmoji([it objectForKey:@"title"]);
            c.icon = MGFolderIcon(archive);
        }
        return c;
    }
    MGChatCellView *v = [tv makeViewWithIdentifier:@"chat" owner:self];
    if (!v) {
        v = [[MGChatCellView alloc] initWithFrame:NSMakeRect(0, 0, col.width, 66)];
        v.identifier = @"chat";
        v.autoresizingMask = NSViewWidthSizable;
    }
    v.chat = [_rows objectAtIndex:row];
    return v;
}

- (void)tableViewSelectionDidChange:(NSNotification *)n {
    if (n.object == _side) {
        NSInteger row = _side.selectedRow;
        if (row < 0 || [self isHeaderRow:row]) return;
        NSDictionary *it = [_sideItems objectAtIndex:row];
        if ([[it objectForKey:@"type"] isEqualToString:@"filter"]) {
            _filter = (MGFilter)[[it objectForKey:@"filter"] intValue];
            _listKey = nil;
        } else {
            _listKey = [it objectForKey:@"key"];
            [[MGStore shared] loadChatsInList:_listKey];
        }
        [self reloadList];
        if (_rows.count) [_list scrollRowToVisible:0];
        return;
    }
    if (_ignoreSelection) return;
    NSInteger row = _list.selectedRow;
    long long cid = (row >= 0 && row < (NSInteger)_rows.count) ? [[_rows objectAtIndex:row] chatId] : 0;
    if (cid == 0 && _selectedChatId) return;
    _selectedChatId = cid;
    [_chatController openChat:cid];
    [self updateTitle];
}

- (void)updateTitle {
    MGStore *store = [MGStore shared];
    MGChat *c = [store chatWithId:_selectedChatId];
    NSString *t = c.title.length ? c.title : @"MaveGram";
    NSString *status = store.connectionState;
    self.window.title = status.length ? [NSString stringWithFormat:@"%@ — %@", t, status] : t;
}

- (void)openChatRequest:(NSNotification *)n {
    long long cid = [[n.userInfo objectForKey:@"chat_id"] longLongValue];
    if (cid) [self selectChat:cid];
}

- (void)selectChat:(long long)chatId {
    if (_search.stringValue.length) _search.stringValue = @"";
    MGChat *c = [[MGStore shared] chatWithId:chatId];
    BOOL visible = c && (_listKey ? [[c.listOrders objectForKey:_listKey] longLongValue] != 0 : MGChatMatches(c, _filter));
    if (c && !visible) {
        _filter = MGFilterAll;
        _listKey = nil;
        [self selectSidebarCurrent];
    }
    _selectedChatId = chatId;
    [self reloadList];
    NSInteger row = [_list selectedRow];
    if (row >= 0) [_list scrollRowToVisible:row];
    [_chatController openChat:chatId];
    [self updateTitle];
}

#pragma mark - Window

- (void)windowDidBecomeKey:(NSNotification *)n { [_chatController windowBecameKey]; }

// Полосы светлеют в неактивном окне, как у системных
- (void)redrawBars {
    [_searchBar setNeedsDisplay:YES];
    for (NSView *v in _sidePanel.subviews) [v setNeedsDisplay:YES];
    for (NSView *v in _chatController.view.subviews) if (![v isKindOfClass:[NSScrollView class]]) [v setNeedsDisplay:YES];
}

- (void)windowDidBecomeMain:(NSNotification *)n { [self redrawBars]; }
- (void)windowDidResignMain:(NSNotification *)n { [self redrawBars]; }

@end
