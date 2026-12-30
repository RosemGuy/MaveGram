//
//  MGChatViewController.m
//

#import "MGChatViewController.h"
#import "MGVideoNote.h"
#import "MGStore.h"
#import "MGTDClient.h"
#import "MGImageCache.h"
#import "MGUtil.h"
#import "MGTheme.h"
#import "MGPicker.h"
#import "MGMedia.h"
#import "MGProfile.h"
#import "MGComposerViews.h"

NSString *const MGOpenChatRequestNotification = @"MGOpenChatRequest";
static NSString *const MGMentionUserAttribute = @"MGMentionUserId";
static const CGFloat kReplyPanelH = 36;

static const NSUInteger kPageSize = 50;
static const NSUInteger kMaxKeptMessages = 400;   // больше в памяти не держим, старые отбрасываем

#pragma mark - Header

@interface MGHeaderView : NSView
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, strong) NSImage *avatar;
@property (nonatomic) long long peerId;
@property (nonatomic, unsafe_unretained) id target;   // получает -showProfile:
@end

@implementation MGHeaderView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseDown:(NSEvent *)e {
    if (self.title) [NSApp sendAction:@selector(showProfile:) to:self.target from:self];
}
- (void)resetCursorRects {
    if (self.title) [self addCursorRect:NSMakeRect(0, 0, MIN(self.bounds.size.width, 400), self.bounds.size.height) cursor:[NSCursor pointingHandCursor]];
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    MGAquaBar(b, [self.window isMainWindow], NO, YES);
    if (!self.title) return;
    MGDrawGlossyAvatar(NSMakeRect(12, 7, 34, 34), self.avatar, self.title, self.peerId);
    NSMutableParagraphStyle *p = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    NSShadow *emboss = [NSShadow new];
    emboss.shadowColor = [NSColor colorWithCalibratedWhite:1 alpha:0.7];
    emboss.shadowOffset = NSMakeSize(0, -1);
    [self.title drawWithRect:NSMakeRect(56, 8, b.size.width - 70, 18) options:NSStringDrawingUsesLineFragmentOrigin
                  attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:13], NSParagraphStyleAttributeName: p,
                               NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.15 alpha:1],
                               NSShadowAttributeName: emboss}];
    BOOL online = [self.subtitle isEqualToString:MGL(@"в сети")] || [self.subtitle hasSuffix:@"…"];
    NSColor *sc = online ? [NSColor colorWithCalibratedRed:0.15 green:0.4 blue:0.75 alpha:1]
                         : [NSColor colorWithCalibratedWhite:0.38 alpha:1];
    [(self.subtitle ?: @"") drawWithRect:NSMakeRect(56, 26, b.size.width - 70, 16) options:NSStringDrawingUsesLineFragmentOrigin
                  attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11], NSParagraphStyleAttributeName: p,
                               NSForegroundColorAttributeName: sc, NSShadowAttributeName: emboss}];
}
@end

// Нижняя панель — стандартная серая полоса окна
@interface MGInputBarView : NSView
@end

@implementation MGInputBarView
- (void)drawRect:(NSRect)dirty {
    MGAquaBar(self.bounds, [self.window isMainWindow], YES, NO);
}
@end

// Белое закруглённое поле, как в «Сообщениях»; внутри живёт NSTextView
@interface MGInsetView : NSView
@property (nonatomic) BOOL focused;
@end

@implementation MGInsetView
- (void)drawRect:(NSRect)dirty {
    CGFloat r = MIN(11, (self.bounds.size.height - 3) / 2);
    MGAquaField(NSInsetRect(self.bounds, 2, 2), r, self.focused);
}
@end

#pragma mark - Controller

@implementation MGChatViewController {
    NSView *_view;
    MGHeaderView *_header;
    NSScrollView *_scroll;
    MGPassThroughTableView *_table;
    MGInputBarView *_inputBar;
    MGInsetView *_inset;
    NSPopover *_picker;
    NSButton *_emojiButton;
    NSButton *_attachButton, *_sendButton, *_actionButton;   // action — «Подписаться» / звук в каналах
    NSScrollView *_inputScroll;
    MGInputTextView *_input;
    NSTextField *_empty;

    NSMutableArray *_messages;     // MGMessage по возрастанию id
    NSMutableDictionary *_byId;
    NSMutableArray *_rows;         // MGMessage или NSString (дата)
    BOOL _loading, _reachedEnd;
    NSUInteger _generation;
    CGFloat _lastWidth;
    CGFloat _inputBarHeight;
    NSTimeInterval _lastTypingSent;

    // Ответ
    MGMessage *_replyTo;
    MGReplyPanel *_replyPanel;
    long long _jumpTarget;          // ждём, пока догрузится история до этого сообщения
    int _jumpPages;
    // Упоминания
    MGMentionList *_mentionList;
    NSRange _mentionRange;          // «@запрос» в поле ввода
    NSUInteger _mentionQueryGen;
    MGJumpButton *_mentionButton;
}

- (id)init {
    if ((self = [super init])) {
        _messages = [NSMutableArray new];
        _byId = [NSMutableDictionary new];
        _rows = [NSMutableArray new];
        _inputBarHeight = 52;
        [self buildUI];
        [self observe];
        [self showEmptyState:YES];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSView *)view { return _view; }

#pragma mark UI

- (void)buildUI {
    _view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 500)];
    _view.autoresizesSubviews = YES;
    CGFloat W = 600, H = 500;

    _header = [[MGHeaderView alloc] initWithFrame:NSMakeRect(0, H - 54, W, 54)];
    _header.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    _header.target = self;
    _header.toolTip = MGL(@"Сведения");
    [_view addSubview:_header];

    _inputBar = [[MGInputBarView alloc] initWithFrame:NSMakeRect(0, 0, W, _inputBarHeight)];
    _inputBar.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [_view addSubview:_inputBar];

    NSButton *attach = [[NSButton alloc] initWithFrame:NSMakeRect(10, 13, 32, 25)];
    attach.bezelStyle = NSTexturedRoundedBezelStyle;
    attach.image = [NSImage imageNamed:NSImageNameAddTemplate];
    attach.imagePosition = NSImageOnly;
    attach.target = self; attach.action = @selector(attach:);
    attach.toolTip = MGL(@"Отправить файл, фото или видеосообщение");
    _attachButton = attach;
    attach.autoresizingMask = NSViewMaxYMargin;
    [_inputBar addSubview:attach];

    NSButton *send = [[NSButton alloc] initWithFrame:NSMakeRect(W - 96, 13, 86, 25)];
    send.bezelStyle = NSTexturedRoundedBezelStyle;
    send.title = MGL(@"Отправить");
    send.target = self; send.action = @selector(send:);
    send.toolTip = MGL(@"Отправить (Return). Новая строка — ⌥Return");
    _sendButton = send;

    // Вместо поля ввода там, где писать нельзя (каналы): одна кнопка по центру
    _actionButton = [[NSButton alloc] initWithFrame:NSMakeRect(floor((W - 240) / 2), 13, 240, 25)];
    _actionButton.bezelStyle = NSTexturedRoundedBezelStyle;
    _actionButton.target = self; _actionButton.action = @selector(composerAction:);
    _actionButton.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin;
    _actionButton.hidden = YES;
    [_inputBar addSubview:_actionButton];
    send.autoresizingMask = NSViewMinXMargin | NSViewMaxYMargin;
    [_inputBar addSubview:send];

    MGInsetView *inset = [[MGInsetView alloc] initWithFrame:NSMakeRect(48, 9, W - 48 - 104, _inputBarHeight - 17)];
    inset.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [_inputBar addSubview:inset];
    _inset = inset;

    // Смайлик внутри поля, справа — как в «Сообщениях»
    NSButton *emoji = [[NSButton alloc] initWithFrame:NSMakeRect(inset.bounds.size.width - 28, 4, 24, inset.bounds.size.height - 8)];
    emoji.bordered = NO;
    emoji.title = @"☺";
    emoji.font = [NSFont systemFontOfSize:17];
    [emoji.cell setHighlightsBy:NSContentsCellMask];
    emoji.target = self; emoji.action = @selector(emoji:);
    emoji.toolTip = MGL(@"Эмодзи и символы (⌃⌘Пробел)");
    emoji.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    [inset addSubview:emoji];
    _emojiButton = emoji;

    NSRect ir = NSInsetRect(inset.bounds, 9, 3);
    ir.size.width -= 24;
    _inputScroll = [[NSScrollView alloc] initWithFrame:ir];
    _inputScroll.borderType = NSNoBorder;
    _inputScroll.drawsBackground = NO;
    _inputScroll.hasVerticalScroller = NO;
    _inputScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    NSSize cs = [_inputScroll contentSize];
    _input = [[MGInputTextView alloc] initWithFrame:NSMakeRect(0, 0, cs.width, cs.height)];
    _input.placeholder = MGL(@"Сообщение");
    _input.font = [NSFont systemFontOfSize:13];
    _input.richText = NO;
    _input.importsGraphics = NO;
    _input.allowsUndo = YES;
    _input.drawsBackground = NO;
    _input.textContainerInset = NSMakeSize(0, 4);
    _input.minSize = NSMakeSize(0, cs.height);
    _input.maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
    _input.verticallyResizable = YES;
    _input.horizontallyResizable = NO;
    _input.autoresizingMask = NSViewWidthSizable;
    _input.textContainer.containerSize = NSMakeSize(cs.width, FLT_MAX);
    _input.textContainer.widthTracksTextView = YES;
    _input.delegate = self;
    _inputScroll.documentView = _input;
    [inset addSubview:_inputScroll];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, _inputBarHeight, W, H - 54 - _inputBarHeight)];
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.borderType = NSNoBorder;
    if (MGThemeIsDark() && [_scroll respondsToSelector:@selector(setScrollerKnobStyle:)])
        _scroll.scrollerKnobStyle = NSScrollerKnobStyleLight;

    _table = [[MGPassThroughTableView alloc] initWithFrame:_scroll.bounds];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"msg"];
    col.resizingMask = NSTableColumnAutoresizingMask;
    col.width = W;
    [_table addTableColumn:col];
    _table.headerView = nil;
    _table.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    _table.intercellSpacing = NSMakeSize(0, 0);
    _table.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    _table.gridStyleMask = NSTableViewGridNone;
    _table.focusRingType = NSFocusRingTypeNone;
    _table.allowsEmptySelection = YES;
    _table.dataSource = self;
    _table.delegate = self;
    [_table registerForDraggedTypes:@[NSFilenamesPboardType]];
    [_table setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
    _scroll.documentView = _table;
    [_table sizeLastColumnToFit];
    [_view addSubview:_scroll];

    _empty = [[NSTextField alloc] initWithFrame:NSMakeRect(0, H / 2 - 12, W, 24)];
    _empty.bezeled = NO; _empty.drawsBackground = NO; _empty.editable = NO; _empty.selectable = NO;
    _empty.alignment = NSCenterTextAlignment;
    _empty.font = [NSFont boldSystemFontOfSize:13];
    _empty.stringValue = MGL(@"Выберите чат, чтобы начать переписку");
    _empty.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin;
    [_view addSubview:_empty];

    _replyPanel = [[MGReplyPanel alloc] initWithFrame:NSMakeRect(0, _inputBarHeight, W, kReplyPanelH)];
    _replyPanel.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    _replyPanel.target = self; _replyPanel.closeAction = @selector(cancelReply:);
    _replyPanel.hidden = YES;
    [_inputBar addSubview:_replyPanel];

    _mentionList = [[MGMentionList alloc] initWithFrame:NSMakeRect(48, _inputBarHeight + 2, 300, 50)];
    _mentionList.target = self; _mentionList.pickAction = @selector(pickMention:);
    _mentionList.hidden = YES;
    [_view addSubview:_mentionList];

    _mentionButton = [[MGJumpButton alloc] initWithFrame:NSMakeRect(W - 58, _inputBarHeight + 12, 40, 46)];
    _mentionButton.autoresizingMask = NSViewMinXMargin | NSViewMaxYMargin;
    _mentionButton.target = self; _mentionButton.action = @selector(jumpToMention:);
    _mentionButton.toolTip = MGL(@"К непрочитанному упоминанию");
    _mentionButton.hidden = YES;
    [_view addSubview:_mentionButton];

    [[_scroll contentView] setPostsBoundsChangedNotifications:YES];
    [_table setPostsFrameChangedNotifications:YES];
    [self applyTheme];
}

- (void)applyTheme {
    NSColor *bg = MGThemeChatBackground();
    _scroll.backgroundColor = bg;
    _table.backgroundColor = bg;
    _input.textColor = [NSColor controlTextColor];
    _input.insertionPointColor = [NSColor controlTextColor];
    _empty.textColor = MGThemeTextSecondary();
    if ([_scroll respondsToSelector:@selector(setScrollerKnobStyle:)])
        _scroll.scrollerKnobStyle = MGThemeIsDark() ? NSScrollerKnobStyleLight : NSScrollerKnobStyleDefault;
    // Пустое состояние — на фоне ленты
    _view.wantsLayer = NO;
    [_header setNeedsDisplay:YES];
    [_inputBar setNeedsDisplay:YES];
    [_input setNeedsDisplay:YES];
    [_table reloadData];
}

- (void)themeChanged:(NSNotification *)n { [self applyTheme]; }

// Панель эмодзи и стикеров — над кнопкой-смайликом
- (void)emoji:(id)sender {
    if (!_chatId) return;
    if (_picker.isShown) { [_picker close]; return; }
    [_view.window makeFirstResponder:_input];
    if (!_picker) {
        MGPickerViewController *vc = [MGPickerViewController new];
        __unsafe_unretained MGChatViewController *me = self;
        vc.onEmoji = ^(NSString *e) {
            [me->_view.window makeFirstResponder:me->_input];
            [me->_input insertText:e];
        };
        vc.onSticker = ^(NSDictionary *st) {
            [me sendSticker:st];
            [me->_picker close];
        };
        _picker = [NSPopover new];
        _picker.contentViewController = vc;
        _picker.behavior = NSPopoverBehaviorTransient;
        _picker.animates = YES;
    }
    NSRect r = _emojiButton.bounds;
    [_picker showRelativeToRect:r ofView:_emojiButton preferredEdge:[_emojiButton isFlipped] ? NSMinYEdge : NSMaxYEdge];
}

- (void)sendSticker:(NSDictionary *)st {
    if (![[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:_chatId]]) return;
    if (!_chatId) return;
    NSDictionary *file = MGDict(st, @"sticker");
    // TDLib 1.8.5x+: файл, размеры и обложка — внутри inputSticker
    NSDictionary *content = @{@"@type": @"inputMessageSticker",
                              @"sticker": @{@"@type": @"inputSticker",
                                            @"sticker": @{@"@type": @"inputFileId", @"id": @(MGInt(file, @"id"))},
                                            @"width": @(MGInt(st, @"width")), @"height": @(MGInt(st, @"height"))},
                              @"emoji": MGStr(st, @"emoji") ?: @""};
    NSMutableDictionary *req = [@{@"@type": @"sendMessage", @"chat_id": @(_chatId), @"input_message_content": content} mutableCopy];
    NSDictionary *reply = [self takeReplyTo];
    if (reply) [req setObject:reply forKey:@"reply_to"];
    [[MGTDClient shared] send:req handler:^(NSDictionary *r) { [self reportSendError:r]; }];
}

// Ошибку отправки показываем, а не глотаем молча
- (void)reportSendError:(NSDictionary *)r {
    if (!MGIsError(r)) return;
    NSLog(@"sendMessage: %@", r);
    NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Не удалось отправить") defaultButton:@"OK" alternateButton:nil
                                   otherButton:nil informativeTextWithFormat:@"%@", MGStr(r, @"message") ?: @""];
    if (_view.window) [a beginSheetModalForWindow:_view.window modalDelegate:nil didEndSelector:NULL contextInfo:NULL];
    else [a runModal];
}

- (void)showEmptyState:(BOOL)empty {
    _empty.hidden = !empty;
    _header.hidden = empty;
    _inputBar.hidden = empty;
    _scroll.hidden = empty;
}

- (void)layoutForInputHeight:(CGFloat)barH {
    if (fabs(barH - _inputBarHeight) < 0.5) return;
    BOOL atBottom = [self isAtBottom];
    _inputBarHeight = barH;
    NSRect b = _view.bounds;
    _inputBar.frame = NSMakeRect(0, 0, b.size.width, barH);
    _scroll.frame = NSMakeRect(0, barH, b.size.width, b.size.height - 54 - barH);
    // Панель ответа — сверху полосы ввода, поле — под ней
    CGFloat extra = [self replyExtra];
    _inset.frame = NSMakeRect(48, 9, b.size.width - 48 - 104, barH - extra - 17);
    _replyPanel.frame = NSMakeRect(0, barH - extra, b.size.width, kReplyPanelH);
    NSRect mb = _mentionButton.frame;
    mb.origin.y = barH + 12;
    _mentionButton.frame = mb;
    [self positionMentionList];
    if (atBottom) [self scrollToBottom];
}

- (CGFloat)replyExtra { return _replyTo ? kReplyPanelH : 0; }

- (CGFloat)inputBarHeightForText {
    [_input.layoutManager ensureLayoutForTextContainer:_input.textContainer];
    CGFloat h = [_input.layoutManager usedRectForTextContainer:_input.textContainer].size.height + 8;
    h = MAX(22, MIN(110, h));
    return MAX(52, h + 26) + [self replyExtra];
}

- (void)focusInput {
    if (![_inputBar isHidden] && ![_inset isHidden]) [_view.window makeFirstResponder:_input];
}

#pragma mark Notifications

- (void)observe {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onNewMessage:) name:MGNewMessageNotification object:nil];
    [nc addObserver:self selector:@selector(onMessageSent:) name:MGMessageSentNotification object:nil];
    [nc addObserver:self selector:@selector(onDeleted:) name:MGMessagesDeletedNotification object:nil];
    [nc addObserver:self selector:@selector(onContent:) name:MGMessageContentNotification object:nil];
    [nc addObserver:self selector:@selector(onChatChanged:) name:MGChatChangedNotification object:nil];
    [nc addObserver:self selector:@selector(onUserChanged:) name:MGUserChangedNotification object:nil];
    [nc addObserver:self selector:@selector(onAction:) name:MGChatActionNotification object:nil];
    [nc addObserver:self selector:@selector(onScroll:) name:NSViewBoundsDidChangeNotification object:[_scroll contentView]];
    [nc addObserver:self selector:@selector(onTableFrame:) name:NSViewFrameDidChangeNotification object:_table];
    [nc addObserver:self selector:@selector(themeChanged:) name:MGThemeChangedNotification object:nil];
    [nc addObserver:self selector:@selector(audioChanged:) name:MGAudioPlayerChangedNotification object:nil];
}

- (void)onNewMessage:(NSNotification *)n {
    NSDictionary *m = [n.userInfo objectForKey:@"message"];
    if (MGLong(m, @"chat_id") != _chatId || !_chatId) return;
    if ([_byId objectForKey:@(MGLong(m, @"id"))]) return;
    BOOL atBottom = [self isAtBottom];
    MGMessage *msg = [[MGMessage alloc] initWithJSON:m];
    [self addMessages:@[msg]];
    [self resolveReplies:@[msg]];
    if (msg.outgoing || atBottom) {
        [self trimIfNeeded];
        [self scrollToBottom];
    }
    if (!msg.outgoing) [self markRead];
}

- (void)onMessageSent:(NSNotification *)n {
    NSDictionary *m = [n.userInfo objectForKey:@"message"];
    if (MGLong(m, @"chat_id") != _chatId) return;
    NSNumber *oldId = [n.userInfo objectForKey:@"old_id"];
    MGMessage *old = [_byId objectForKey:oldId];
    if (old) {
        [_messages removeObject:old];
        [_byId removeObjectForKey:oldId];
    }
    BOOL atBottom = [self isAtBottom];
    MGMessage *sent = [[MGMessage alloc] initWithJSON:m];
    [self addMessages:@[sent]];
    [self resolveReplies:@[sent]];
    if (atBottom) [self scrollToBottom];
}

- (void)onDeleted:(NSNotification *)n {
    if ([[n.userInfo objectForKey:@"chat_id"] longLongValue] != _chatId) return;
    BOOL any = NO;
    for (NSNumber *mid in [n.userInfo objectForKey:@"ids"]) {
        MGMessage *m = [_byId objectForKey:@([mid longLongValue])];
        if (!m) continue;
        [_messages removeObject:m];
        [_byId removeObjectForKey:@([mid longLongValue])];
        any = YES;
    }
    if (any) { [self rebuildRows]; [_table reloadData]; }
}

- (void)onContent:(NSNotification *)n {
    if ([[n.userInfo objectForKey:@"chat_id"] longLongValue] != _chatId) return;
    MGMessage *m = [_byId objectForKey:[n.userInfo objectForKey:@"message_id"]];
    if (!m) return;
    [m applyContent:[n.userInfo objectForKey:@"content"]];
    NSUInteger row = [_rows indexOfObjectIdenticalTo:m];
    if (row == NSNotFound) return;
    [_table noteHeightOfRowsWithIndexesChanged:[NSIndexSet indexSetWithIndex:row]];
    [_table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:row] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
}

- (void)onChatChanged:(NSNotification *)n {
    MGChat *c = n.object;
    if (c.chatId != _chatId) return;
    [self refreshHeader];
    // Галочки прочтения у видимых исходящих
    NSRange vis = [_table rowsInRect:_table.visibleRect];
    for (NSUInteger r = vis.location; r < NSMaxRange(vis) && r < _rows.count; r++) {
        id v = [_table viewAtColumn:0 row:r makeIfNecessary:NO];
        if ([v isKindOfClass:[MGMessageCellView class]]) [v refreshStatus];
    }
}

- (void)onUserChanged:(NSNotification *)n {
    MGChat *c = [[MGStore shared] chatWithId:_chatId];
    if (c && ((MGUser *)n.object).userId == c.privateUserId) [self refreshHeader];
}

- (void)onAction:(NSNotification *)n {
    if ([n.object longLongValue] == _chatId) [self refreshHeader];
}

- (void)onScroll:(NSNotification *)n {
    // Отмечаем прочитанным то, что пролистали (не чаще раза в полсекунды)
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(markRead) object:nil];
    [self performSelector:@selector(markRead) withObject:nil afterDelay:0.5];
    if (!_chatId || _loading || _reachedEnd || !_messages.count) return;
    if (NSMinY([[_scroll contentView] bounds]) < 400) {
        MGMessage *oldest = MGFirst(_messages);
        [self loadHistoryFrom:oldest.messageId initial:NO attempt:0];
    }
}

- (void)onTableFrame:(NSNotification *)n {
    CGFloat w = _table.bounds.size.width;
    if (fabs(w - _lastWidth) < 1) return;
    // Пересчёт высот — дорогой, делаем его после окончания изменения размера
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reflow) object:nil];
    [self performSelector:@selector(reflow) withObject:nil afterDelay:_view.inLiveResize ? 0.15 : 0];
}

- (void)reflow {
    CGFloat w = _table.bounds.size.width;
    if (fabs(w - _lastWidth) < 1 || !_rows.count) { _lastWidth = w; return; }
    BOOL atBottom = [self isAtBottom];
    _lastWidth = w;
    [_table noteHeightOfRowsWithIndexesChanged:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, _rows.count)]];
    if (atBottom) [self scrollToBottom];
}

#pragma mark Chat

- (void)openChat:(long long)chatId {
    [_picker close];
    if (chatId == _chatId) return;
    MGTDClient *client = [MGTDClient shared];
    if (_chatId) [client send:@{@"@type": @"closeChat", @"chat_id": @(_chatId)}];
    // Отпускаем всё от прошлого чата — память важнее мгновенного возврата
    [_messages removeAllObjects];
    [_byId removeAllObjects];
    [_rows removeAllObjects];
    [_table reloadData];
    _generation++;
    _loading = NO;
    _reachedEnd = NO;
    _chatId = chatId;
    [MGStore shared].openChatId = chatId;
    _replyTo = nil;
    _replyPanel.hidden = YES;
    _jumpTarget = 0;
    [self hideMentions];
    [_input setString:@""];
    [self textDidChange:nil];

    [self showEmptyState:(chatId == 0)];
    if (!chatId) return;
    [client send:@{@"@type": @"openChat", @"chat_id": @(chatId)}];
    [self refreshHeader];
    [self loadHistoryFrom:0 initial:YES attempt:0];
    [self focusInput];
}

- (void)refreshHeader {
    MGStore *store = [MGStore shared];
    MGChat *c = [store chatWithId:_chatId];
    if (!c) return;
    _header.title = c.title ?: @"";
    _header.subtitle = [store subtitleForChat:c];
    _header.peerId = c.chatId;
    [self updateMentionButton:c];
    NSDictionary *photo = c.photoSmall;
    NSString *path = photo ? [store localPathForFile:photo] : nil;
    _header.avatar = path ? [[MGImageCache shared] cachedImageForPath:path pointSize:38] : nil;
    if (photo && !_header.avatar) {
        long long cid = _chatId;
        [store fetchFile:photo priority:8 completion:^(NSString *p) {
            [[MGImageCache shared] loadImageAtPath:p pointSize:38 completion:^(NSImage *img) {
                if (cid != self->_chatId) return;
                self->_header.avatar = img;
                [self->_header setNeedsDisplay:YES];
            }];
        }];
    }
    [_header setNeedsDisplay:YES];
    _input.placeholder = (c.kind == MGChatKindChannel) ? MGL(@"Сообщение в канал") : MGL(@"Сообщение");
    [_input setNeedsDisplay:YES];
    [self updateComposer:c];
}

// Поле ввода — только если писать можно; иначе кнопка «Подписаться» или звук
- (void)updateComposer:(MGChat *)c {
    MGStore *store = [MGStore shared];
    BOOL canPost = [store canPostInChat:c];
    _attachButton.hidden = !canPost;
    _sendButton.hidden = !canPost;
    _inset.hidden = !canPost;
    _actionButton.hidden = canPost;
    if (canPost) return;
    [_picker close];
    [self setReplyTo:nil];
    [self hideMentions];
    if (_inputBarHeight != 52) [self layoutForInputHeight:52];
    if ([store hasLeftChat:c]) {
        _actionButton.title = c.kind == MGChatKindChannel ? MGL(@"Подписаться") : MGL(@"Вступить в группу");
        _actionButton.tag = 1;
    } else {
        _actionButton.title = [store isChatMuted:c] ? MGL(@"Включить уведомления") : MGL(@"Выключить уведомления");
        _actionButton.tag = 2;
    }
    if ([_view.window firstResponder] == _input) [_view.window makeFirstResponder:_table];
}

- (void)composerAction:(id)sender {
    MGStore *store = [MGStore shared];
    MGChat *c = [store chatWithId:_chatId];
    if (!c) return;
    if (_actionButton.tag == 1) {
        [[MGTDClient shared] send:@{@"@type": @"joinChat", @"chat_id": @(c.chatId)}];
    } else {
        [store setChat:c muted:![store isChatMuted:c]];
    }
}

- (void)loadHistoryFrom:(long long)fromId initial:(BOOL)initial attempt:(int)attempt {
    if (_loading || _reachedEnd || !_chatId) return;
    _loading = YES;
    NSUInteger gen = _generation;
    [[MGTDClient shared] send:@{@"@type": @"getChatHistory", @"chat_id": @(_chatId), @"from_message_id": @(fromId),
                                @"offset": @0, @"limit": @(kPageSize), @"only_local": @NO}
                      handler:^(NSDictionary *r) {
        if (gen != self->_generation) return;
        self->_loading = NO;
        if (MGIsError(r)) return;
        NSArray *list = MGArray(r, @"messages");
        NSMutableArray *fresh = [NSMutableArray array];
        for (NSDictionary *m in list) {
            if (![self->_byId objectForKey:@(MGLong(m, @"id"))]) [fresh addObject:[[MGMessage alloc] initWithJSON:m]];
        }
        if (!fresh.count) {
            if (fromId != 0) self->_reachedEnd = YES;
            return;
        }
        NSClipView *clip = [self->_scroll contentView];
        CGFloat oldH = self->_table.frame.size.height, oldY = clip.bounds.origin.y;
        [self addMessages:fresh];
        [self resolveReplies:fresh];
        if (initial) {
            [self scrollToBottom];
            [self markRead];
        } else {
            CGFloat dy = self->_table.frame.size.height - oldH;
            [clip scrollToPoint:NSMakePoint(0, oldY + dy)];
            [self->_scroll reflectScrolledClipView:clip];
        }
        if (self->_jumpTarget) { [self continueJump]; return; }
        // Первый ответ TDLib часто содержит 1 сообщение (из кэша) — догружаем
        if (self->_messages.count < 25 && attempt < 3) {
            MGMessage *oldest = MGFirst(self->_messages);
            [self loadHistoryFrom:oldest.messageId initial:initial attempt:attempt + 1];
        }
    }];
}

- (void)addMessages:(NSArray *)list {
    for (MGMessage *m in list) {
        if ([_byId objectForKey:@(m.messageId)]) continue;
        [_byId setObject:m forKey:@(m.messageId)];
        [_messages addObject:m];
    }
    [_messages sortUsingComparator:^NSComparisonResult(MGMessage *a, MGMessage *b) {
        if (a.messageId == b.messageId) return NSOrderedSame;
        return a.messageId < b.messageId ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSArray *oldRows = [_rows copy];
    NSIndexSet *changed = [self rebuildRows];
    // Если добавили только в конец — вставляем строки, а не перезагружаем всё
    BOOL prefix = oldRows.count && oldRows.count <= _rows.count;
    for (NSUInteger i = 0; prefix && i < oldRows.count; i++) {
        id a = [oldRows objectAtIndex:i], b = [_rows objectAtIndex:i];
        if (a != b && !([a isKindOfClass:[NSString class]] && [a isEqual:b])) prefix = NO;
    }
    if (prefix) {
        NSRange tail = NSMakeRange(oldRows.count, _rows.count - oldRows.count);
        // У прежнего последнего сообщения серии мог пропасть аватар — перерисуем
        NSMutableIndexSet *redo = [changed mutableCopy];
        [redo removeIndexesInRange:tail];
        if (redo.count) {
            [_table noteHeightOfRowsWithIndexesChanged:redo];
            [_table reloadDataForRowIndexes:redo columnIndexes:[NSIndexSet indexSetWithIndex:0]];
        }
        if (tail.length) [_table insertRowsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:tail] withAnimation:NSTableViewAnimationEffectNone];
    } else {
        [_table reloadData];
    }
}

- (void)trimIfNeeded {
    if (_messages.count <= kMaxKeptMessages) return;
    NSUInteger drop = _messages.count - kMaxKeptMessages / 2;
    for (NSUInteger i = 0; i < drop; i++) [_byId removeObjectForKey:@([[_messages objectAtIndex:i] messageId])];
    [_messages removeObjectsInRange:NSMakeRange(0, drop)];
    _reachedEnd = NO;
    [self rebuildRows];
    [_table reloadData];
}

// Серия — подряд идущие входящие сообщения одного автора в пределах дня
static BOOL MGSameRun(MGMessage *a, MGMessage *b) {
    if (!a || !b) return NO;
    if (a.style == MGMessageStyleService || b.style == MGMessageStyleService) return NO;
    return a.outgoing == b.outgoing && a.senderId == b.senderId && a.senderIsChat == b.senderIsChat
        && MGSameDay(a.date, b.date) && abs(a.date - b.date) < 15 * 60;
}

// Возвращает строки, у которых поменялись имя/аватар (их надо перерисовать)
- (NSIndexSet *)rebuildRows {
    [_rows removeAllObjects];
    NSMutableIndexSet *changed = [NSMutableIndexSet indexSet];
    MGStore *store = [MGStore shared];
    MGChat *chat = [store chatWithId:_chatId];
    BOOL group = chat.kind == MGChatKindGroup;
    int lastDate = 0;
    NSUInteger n = _messages.count;
    for (NSUInteger i = 0; i < n; i++) {
        MGMessage *m = [_messages objectAtIndex:i];
        if (!lastDate || !MGSameDay(lastDate, m.date)) [_rows addObject:MGFormatDay(m.date)];
        lastDate = m.date;
        MGMessage *prev = i > 0 ? [_messages objectAtIndex:i - 1] : nil;
        MGMessage *next = i + 1 < n ? [_messages objectAtIndex:i + 1] : nil;
        BOOL column = group && !m.outgoing && m.style != MGMessageStyleService;
        BOOL shows = column && m.style == MGMessageStyleBubble && !m.mediaIsRound && !m.mediaIsSticker && !MGSameRun(prev, m);
        BOOL avatar = column && !MGSameRun(m, next);
        if (shows != m.showsSender || avatar != m.showsAvatar || column != m.avatarColumn) {
            m.showsSender = shows; m.showsAvatar = avatar; m.avatarColumn = column;
            [m invalidateLayout];
            [changed addIndex:_rows.count];
        }
        if (column && !m.senderName) {
            m.senderName = m.senderIsChat ? [store chatWithId:m.senderId].title : [store userWithId:m.senderId].fullName;
            [m invalidateLayout];
        }
        [_rows addObject:m];
    }
    return changed;
}

- (BOOL)isAtBottom {
    NSRect vis = [[_scroll contentView] documentVisibleRect];
    return NSMaxY(vis) >= _table.frame.size.height - 40;
}

- (void)scrollToBottom {
    if (_rows.count) [_table scrollRowToVisible:_rows.count - 1];
}

- (void)markRead {
    if (!_chatId || ![NSApp isActive] || !_view.window.isKeyWindow) return;
    NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSet];
    NSUInteger n = _messages.count;
    for (NSUInteger i = n > 50 ? n - 50 : 0; i < n; i++) {
        MGMessage *m = [_messages objectAtIndex:i];
        if (!m.outgoing) [ids addObject:@(m.messageId)];
    }
    // И то, что сейчас на экране (пролистали вверх): иначе упоминания там остаются непрочитанными
    NSRange vis = [_table rowsInRect:_table.visibleRect];
    for (NSUInteger r = vis.location; r < NSMaxRange(vis) && r < _rows.count; r++) {
        id m = [_rows objectAtIndex:r];
        if ([m isKindOfClass:[MGMessage class]] && ![m outgoing]) [ids addObject:@([m messageId])];
    }
    if (!ids.count) return;
    [[MGTDClient shared] send:@{@"@type": @"viewMessages", @"chat_id": @(_chatId), @"message_ids": ids.array, @"force_read": @YES}];
}

- (void)windowBecameKey { [self markRead]; }

#pragma mark Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return _rows.count; }

- (CGFloat)tableView:(NSTableView *)tv heightOfRow:(NSInteger)row {
    id obj = [_rows objectAtIndex:row];
    if ([obj isKindOfClass:[NSString class]]) return 32;
    CGFloat w = tv.tableColumns.count ? [[tv.tableColumns objectAtIndex:0] width] : tv.bounds.size.width;
    return [MGMessageCellView heightForMessage:obj width:w];
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    id obj = [_rows objectAtIndex:row];
    if ([obj isKindOfClass:[NSString class]]) {
        MGDayCellView *v = [tv makeViewWithIdentifier:@"day" owner:self];
        if (!v) { v = [[MGDayCellView alloc] initWithFrame:NSMakeRect(0, 0, col.width, 32)]; v.identifier = @"day"; }
        v.text = obj;
        [v setNeedsDisplay:YES];
        return v;
    }
    MGMessageCellView *v = [tv makeViewWithIdentifier:@"msg" owner:self];
    if (!v) {
        v = [[MGMessageCellView alloc] initWithFrame:NSMakeRect(0, 0, col.width, 40)];
        v.identifier = @"msg";
        v.owner = self;
    }
    [v setFrameSize:NSMakeSize(col.width, [self tableView:tv heightOfRow:row])];
    v.message = obj;
    return v;
}

- (BOOL)tableView:(NSTableView *)tv shouldSelectRow:(NSInteger)row { return NO; }

// Перетаскивание файлов в ленту — отправка
- (NSDragOperation)tableView:(NSTableView *)tv validateDrop:(id<NSDraggingInfo>)info proposedRow:(NSInteger)row
       proposedDropOperation:(NSTableViewDropOperation)op {
    if (!_chatId) return NSDragOperationNone;
    [tv setDropRow:-1 dropOperation:NSTableViewDropOn];
    return NSDragOperationCopy;
}

- (BOOL)tableView:(NSTableView *)tv acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op {
    NSArray *files = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
    for (NSString *p in files) [self sendFile:p];
    return files.count > 0;
}

#pragma mark Cell owner

- (BOOL)isMessageRead:(MGMessage *)m {
    if (!m.outgoing) return NO;
    MGChat *c = [[MGStore shared] chatWithId:m.chatId];
    return c && m.messageId <= c.lastReadOutboxId;
}

- (void)messageCell:(MGMessageCellView *)cell clickedMediaOf:(MGMessage *)m {
    if (m.mediaIsSticker) return;   // открывать .webp в Просмотре бессмысленно
    if (m.mediaIsVideo && m.attachment) { [self playVideoOf:m]; return; }
    NSDictionary *file = m.attachment ?: m.fullMediaFile ?: m.mediaFile;
    [self openFile:file reveal:NO];
}

// Видео, GIF и видеосообщения — во встроенном окне плеера
- (void)playVideoOf:(MGMessage *)m {
    NSDictionary *file = m.attachment;
    NSString *oldSub = _header.subtitle;
    BOOL already = [[MGStore shared] localPathForFile:file] != nil;
    if (!already) {
        _header.subtitle = [NSString stringWithFormat:MGL(@"загрузка видео %@…"), MGFormatBytes(MGLong(file, @"size"))];
        [_header setNeedsDisplay:YES];
    }
    long long cid = _chatId;
    NSString *title = [[MGStore shared] chatWithId:cid].title;
    NSSize size = NSMakeSize(m.mediaWidth, m.mediaHeight);
    [[MGStore shared] fetchFile:file priority:32 completion:^(NSString *path) {
        if (cid == self->_chatId && !already) { self->_header.subtitle = oldSub; [self refreshHeader]; }
        [[MGVideoWindow shared] playFileAtPath:path title:title size:size];
    }];
}

- (void)messageCell:(MGMessageCellView *)cell toggleAudioOf:(MGMessage *)m {
    [[MGAudioPlayer shared] toggleMessage:m];
}

- (void)audioChanged:(NSNotification *)n {
    MGMessage *m = [_byId objectForKey:[n.userInfo objectForKey:@"message_id"]];
    if (!m) return;
    NSUInteger row = [_rows indexOfObjectIdenticalTo:m];
    if (row == NSNotFound) return;
    id v = [_table viewAtColumn:0 row:row makeIfNecessary:NO];
    if ([v isKindOfClass:[MGMessageCellView class]]) [v refreshAudio];
}

- (void)showProfile:(id)sender {
    MGChat *c = [[MGStore shared] chatWithId:_chatId];
    if (c) [MGProfile showForChat:c relativeToView:_header];
}

- (void)openFile:(NSDictionary *)file reveal:(BOOL)reveal {
    if (!file) return;
    NSString *oldSub = _header.subtitle;
    BOOL already = [[MGStore shared] localPathForFile:file] != nil;
    if (!already) {
        _header.subtitle = [NSString stringWithFormat:MGL(@"загрузка файла %@…"), MGFormatBytes(MGLong(file, @"size"))];
        [_header setNeedsDisplay:YES];
    }
    long long cid = _chatId;
    [[MGStore shared] fetchFile:file priority:32 completion:^(NSString *path) {
        if (cid == self->_chatId && !already) { self->_header.subtitle = oldSub; [self refreshHeader]; }
        NSString *ext = [[path pathExtension] lowercaseString];
        // То, что 10.8/10.9 открыть не умеет (ogg/opus/webp/tgs), просто показываем в Finder
        BOOL unsupported = [@[@"ogg", @"oga", @"opus", @"webp", @"tgs", @"webm"] containsObject:ext];
        if (reveal || unsupported || ![[NSWorkspace sharedWorkspace] openFile:path])
            [[NSWorkspace sharedWorkspace] selectFile:path inFileViewerRootedAtPath:@""];
    }];
}

- (BOOL)textView:(NSTextView *)tv clickedOnLink:(id)link atIndex:(NSUInteger)idx {
    NSURL *url = [link isKindOfClass:[NSURL class]] ? link : [NSURL URLWithString:[link description]];
    if ([url.scheme isEqualToString:@"mgmention"] || [url.scheme isEqualToString:@"mguser"]) {
        [self openMentionURL:url];
        return YES;
    }
    if (![url.scheme isEqualToString:@"mgfile"]) return NO;   // обычные ссылки откроет система
    if ([tv isKindOfClass:[MGMessageTextView class]]) {
        MGMessage *m = ((MGMessageTextView *)tv).message;
        [self openFile:m.attachment reveal:NO];
    }
    return YES;
}

- (NSMenu *)menuForMessage:(MGMessage *)m {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    if (!m) return menu;
    NSMenuItem *it;
    if (m.style != MGMessageStyleService && [[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:_chatId]]) {
        it = [menu addItemWithTitle:MGL(@"Ответить") action:@selector(replyMenu:) keyEquivalent:@""];
        it.target = self; it.representedObject = m;
        [menu addItem:[NSMenuItem separatorItem]];
    }
    if (m.plainText.length) {
        it = [menu addItemWithTitle:MGL(@"Копировать текст") action:@selector(copyMessage:) keyEquivalent:@""];
        it.target = self; it.representedObject = m;
    }
    if (m.attachment || m.fullMediaFile) {
        it = [menu addItemWithTitle:MGL(@"Открыть") action:@selector(openMessageFile:) keyEquivalent:@""];
        it.target = self; it.representedObject = m;
        it = [menu addItemWithTitle:MGL(@"Показать в Finder") action:@selector(revealMessageFile:) keyEquivalent:@""];
        it.target = self; it.representedObject = m;
    }
    if (m.style != MGMessageStyleService) {
        [menu addItem:[NSMenuItem separatorItem]];
        it = [menu addItemWithTitle:MGL(@"Удалить…") action:@selector(deleteMessage:) keyEquivalent:@""];
        it.target = self; it.representedObject = m;
    }
    return menu;
}

- (void)copyMessage:(NSMenuItem *)sender {
    MGMessage *m = sender.representedObject;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb writeObjects:@[m.plainText ?: @""]];
}

- (void)openMessageFile:(NSMenuItem *)sender {
    MGMessage *m = sender.representedObject;
    [self openFile:m.attachment ?: m.fullMediaFile reveal:NO];
}

- (void)revealMessageFile:(NSMenuItem *)sender {
    MGMessage *m = sender.representedObject;
    [self openFile:m.attachment ?: m.fullMediaFile reveal:YES];
}

- (void)deleteMessage:(NSMenuItem *)sender {
    MGMessage *m = sender.representedObject;
    NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Удалить сообщение?")
                                 defaultButton:MGL(@"Удалить у всех")
                               alternateButton:MGL(@"Отмена")
                                   otherButton:MGL(@"Удалить у меня")
                     informativeTextWithFormat:@"%@", MGL(@"Это действие нельзя отменить.")];
    NSInteger r = [a runModal];
    if (r == NSAlertAlternateReturn) return;
    BOOL revoke = (r == NSAlertDefaultReturn);
    [[MGTDClient shared] send:@{@"@type": @"deleteMessages", @"chat_id": @(m.chatId), @"message_ids": @[@(m.messageId)],
                                @"revoke": @(revoke)}];
}

#pragma mark Input

- (BOOL)textView:(NSTextView *)tv doCommandBySelector:(SEL)sel {
    if (tv != _input) return NO;
    if (![_mentionList isHidden]) {
        if (sel == @selector(moveUp:)) { [_mentionList moveBy:-1]; return YES; }
        if (sel == @selector(moveDown:)) { [_mentionList moveBy:1]; return YES; }
        if (sel == @selector(insertTab:) || (sel == @selector(insertNewline:) && !([[NSApp currentEvent] modifierFlags] & NSShiftKeyMask))) {
            [self pickMention:[_mentionList selectedItem]];
            return YES;
        }
        if (sel == @selector(cancelOperation:)) { [self hideMentions]; return YES; }
    }
    if (sel == @selector(cancelOperation:) && _replyTo) { [self setReplyTo:nil]; return YES; }
    if (sel == @selector(insertNewline:)) {
        NSUInteger flags = [[NSApp currentEvent] modifierFlags];
        if (flags & (NSShiftKeyMask | NSAlternateKeyMask | NSCommandKeyMask)) {
            [tv insertNewlineIgnoringFieldEditor:nil];
        } else {
            [self send:nil];
        }
        return YES;
    }
    return NO;
}

- (void)textDidChange:(NSNotification *)n {
    if (n && n.object != _input) return;
    [self layoutForInputHeight:[self inputBarHeightForText]];
    [self updateMentionQuery];

    // «печатает…» собеседнику, не чаще раза в 5 секунд
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (n && _input.string.length && now - _lastTypingSent > 5 && _chatId) {
        _lastTypingSent = now;
        [[MGTDClient shared] send:@{@"@type": @"sendChatAction", @"chat_id": @(_chatId),
                                    @"action": @{@"@type": @"chatActionTyping"}}];
    }
}

- (void)send:(id)sender {
    if (![[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:_chatId]]) return;
    NSString *full = _input.string;
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSString *text = [full stringByTrimmingCharactersInSet:ws];
    if (!text.length || !_chatId) return;
    // Упоминания без @username — сущности textEntityTypeMentionName по диапазонам в поле ввода
    NSUInteger lead = 0;
    while (lead < full.length && [ws characterIsMember:[full characterAtIndex:lead]]) lead++;
    NSMutableArray *entities = [NSMutableArray array];
    [_input.textStorage enumerateAttribute:MGMentionUserAttribute inRange:NSMakeRange(0, full.length) options:0
                                usingBlock:^(id value, NSRange range, BOOL *stop) {
        if (!value || range.location < lead || range.location - lead + range.length > text.length) return;
        [entities addObject:@{@"@type": @"textEntity", @"offset": @(range.location - lead), @"length": @(range.length),
                              @"type": @{@"@type": @"textEntityTypeMentionName", @"user_id": value}}];
    }];
    NSMutableDictionary *req = [@{@"@type": @"sendMessage", @"chat_id": @(_chatId),
                                  @"input_message_content": @{@"@type": @"inputMessageText",
                                                              @"text": @{@"@type": @"formattedText", @"text": text, @"entities": entities}}} mutableCopy];
    NSDictionary *reply = [self takeReplyTo];
    if (reply) [req setObject:reply forKey:@"reply_to"];
    [self hideMentions];
    [[MGTDClient shared] send:req
                      handler:^(NSDictionary *r) {
        if (!MGIsError(r)) return;
        NSAlert *a = [NSAlert alertWithMessageText:MGL(@"Не удалось отправить сообщение") defaultButton:@"OK" alternateButton:nil
                                       otherButton:nil informativeTextWithFormat:@"%@", MGStr(r, @"message") ?: @""];
        [a runModal];
    }];
    [_input setString:@""];
    [_input setTypingAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: [NSColor textColor]}];
    [self textDidChange:nil];
    _lastTypingSent = 0;
}

// «+» — меню, как у кнопки «Поделиться» в программах OS X
- (void)attach:(id)sender {
    if (!_chatId) return;
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    [m addItemWithTitle:MGL(@"Файл или фото…") action:@selector(chooseFile:) keyEquivalent:@""].target = self;
    [m addItemWithTitle:MGL(@"Видеосообщение…") action:@selector(recordVideoNote:) keyEquivalent:@""].target = self;
    NSButton *b = sender;
    // Над кнопкой: панель ввода внизу окна, меню вниз ушло бы за его край
    CGFloat h = m.size.height;
    NSPoint at = [b isFlipped] ? NSMakePoint(0, -h - 4) : NSMakePoint(0, NSMaxY(b.bounds) + h + 4);
    [m popUpMenuPositioningItem:nil atLocation:at inView:b];
}

- (void)recordVideoNote:(id)sender {
    long long chatId = _chatId;
    if (!chatId || ![[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:chatId]]) return;
    long long replyId = _replyTo.chatId == chatId ? _replyTo.messageId : 0;
    [MGVideoNoteRecorder beginSheetForWindow:_view.window completion:^(NSString *path, int duration, int length, NSString *thumb) {
        // TDLib 1.8.5x+: файл, длительность, сторона и обложка — внутри inputVideoNote
        NSMutableDictionary *vn = [@{@"@type": @"inputVideoNote",
                                     @"video_note": @{@"@type": @"inputFileLocal", @"path": path},
                                     @"duration": @(duration), @"length": @(length)} mutableCopy];
        if (thumb) [vn setObject:@{@"@type": @"inputThumbnail", @"thumbnail": @{@"@type": @"inputFileLocal", @"path": thumb},
                                   @"width": @160, @"height": @160} forKey:@"thumbnail"];
        NSDictionary *note = @{@"@type": @"inputMessageVideoNote", @"video_note": vn};
        NSMutableDictionary *req = [@{@"@type": @"sendMessage", @"chat_id": @(chatId), @"input_message_content": note} mutableCopy];
        if (replyId) {
            [req setObject:@{@"@type": @"inputMessageReplyToMessage", @"message_id": @(replyId)} forKey:@"reply_to"];
            if (self->_replyTo.messageId == replyId) [self setReplyTo:nil];
        }
        [[MGTDClient shared] send:req handler:^(NSDictionary *r) { [self reportSendError:r]; }];
    }];
}

- (void)chooseFile:(id)sender {
    if (!_chatId) return;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.allowsMultipleSelection = YES;
    p.canChooseDirectories = NO;
    p.prompt = MGL(@"Отправить");
    [p beginSheetModalForWindow:_view.window completionHandler:^(NSInteger result) {
        if (result != NSFileHandlingPanelOKButton) return;
        for (NSURL *u in p.URLs) [self sendFile:u.path];
    }];
}

- (void)sendFile:(NSString *)path {
    if (![[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:_chatId]]) return;
    if (!path || !_chatId) return;
    NSString *ext = [[path pathExtension] lowercaseString];
    NSDictionary *inputFile = @{@"@type": @"inputFileLocal", @"path": path};
    NSDictionary *content;
    if ([@[@"jpg", @"jpeg", @"png"] containsObject:ext]) {
        content = @{@"@type": @"inputMessagePhoto",
                    @"photo": @{@"@type": @"inputPhoto", @"photo": inputFile, @"width": @0, @"height": @0}};
    } else {
        content = @{@"@type": @"inputMessageDocument",
                    @"document": @{@"@type": @"inputDocument", @"document": inputFile}};
    }
    NSMutableDictionary *req = [@{@"@type": @"sendMessage", @"chat_id": @(_chatId), @"input_message_content": content} mutableCopy];
    NSDictionary *reply = [self takeReplyTo];
    if (reply) [req setObject:reply forKey:@"reply_to"];
    [[MGTDClient shared] send:req handler:^(NSDictionary *r) { [self reportSendError:r]; }];
}

#pragma mark Replies

- (void)replyToMessage:(MGMessage *)m {
    if (!m || m.style == MGMessageStyleService) return;
    if (![[MGStore shared] canPostInChat:[[MGStore shared] chatWithId:_chatId]]) return;
    [self setReplyTo:m];
    [self focusInput];
}

- (void)replyMenu:(NSMenuItem *)sender { [self replyToMessage:sender.representedObject]; }
- (void)cancelReply:(id)sender { [self setReplyTo:nil]; [self focusInput]; }

- (NSString *)senderNameOf:(MGMessage *)m {
    MGStore *store = [MGStore shared];
    if (m.senderIsChat) return [store chatWithId:m.senderId].title ?: @"…";
    return [store userWithId:m.senderId].fullName ?: @"…";
}

- (NSString *)summaryOf:(MGMessage *)m {
    NSString *t = m.plainText.length ? m.plainText : nil;
    if (!t && m.mediaIsRound) t = MGL(@"Видеосообщение");
    if (!t && m.mediaIsSticker) t = MGL(@"Стикер");
    if (!t && m.audioIsVoice) t = MGL(@"Голосовое сообщение");
    if (!t && m.audioFile) t = m.audioTitle ?: MGL(@"Аудио");
    if (!t && m.mediaIsVideo) t = MGL(@"Видео");
    if (!t && m.mediaFile) t = MGL(@"Фото");
    return t ?: MGL(@"Сообщение");
}

- (void)setReplyTo:(MGMessage *)m {
    _replyTo = m;
    _replyPanel.hidden = (m == nil);
    if (m) {
        _replyPanel.name = [self senderNameOf:m];
        _replyPanel.text = [self summaryOf:m];
        [_replyPanel setNeedsDisplay:YES];
    }
    _inputBarHeight = -1;   // принудительный пересчёт раскладки
    [self layoutForInputHeight:[self inputBarHeightForText]];
}

- (NSDictionary *)takeReplyTo {
    if (!_replyTo || _replyTo.chatId != _chatId) return nil;
    NSDictionary *d = @{@"@type": @"inputMessageReplyToMessage", @"message_id": @(_replyTo.messageId)};
    [self setReplyTo:nil];
    return d;
}

// Заполняет автора и текст исходных сообщений: из загруженных или запросом getRepliedMessage
- (void)resolveReplies:(NSArray *)list {
    for (MGMessage *m in list) {
        if (!m.replyToMessageId || m.replyName || m.replyResolving) continue;
        MGMessage *orig = m.replyInChatId == _chatId ? [_byId objectForKey:@(m.replyToMessageId)] : nil;
        if (orig) {
            m.replyName = [self senderNameOf:orig];
            if (!m.replyPreview) m.replyPreview = [self summaryOf:orig];
            [m invalidateLayout];
            continue;
        }
        m.replyResolving = YES;
        NSUInteger gen = _generation;
        [[MGTDClient shared] send:@{@"@type": @"getRepliedMessage", @"chat_id": @(m.chatId), @"message_id": @(m.messageId)}
                          handler:^(NSDictionary *r) {
            m.replyResolving = NO;
            if (!MGIsError(r)) {
                m.replyName = MGSenderName(MGDict(r, @"sender_id"));
                if (!m.replyPreview) m.replyPreview = MGContentSummary(MGDict(r, @"content"));
            }
            if (gen != self->_generation) return;
            [m invalidateLayout];
            [self reloadMessage:m];
        }];
    }
}

- (void)reloadMessage:(MGMessage *)m {
    NSUInteger row = [_rows indexOfObjectIdenticalTo:m];
    if (row == NSNotFound) return;
    BOOL atBottom = [self isAtBottom];
    NSIndexSet *ix = [NSIndexSet indexSetWithIndex:row];
    [_table noteHeightOfRowsWithIndexesChanged:ix];
    [_table reloadDataForRowIndexes:ix columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    if (atBottom) [self scrollToBottom];
}

- (void)messageCell:(MGMessageCellView *)cell clickedReplyOf:(MGMessage *)m {
    if (m.replyInChatId && m.replyInChatId != _chatId) {
        [[NSNotificationCenter defaultCenter] postNotificationName:MGOpenChatRequestNotification object:self
                                                          userInfo:@{@"chat_id": @(m.replyInChatId)}];
        return;
    }
    [self jumpToMessage:m.replyToMessageId pages:12];
}

// Прокрутка к сообщению; если его ещё нет в ленте — догружаем историю постранично
- (void)jumpToMessage:(long long)mid pages:(int)pages {
    if (!mid) return;
    if ([self revealMessage:mid]) return;
    _jumpTarget = mid;
    _jumpPages = pages;
    [self continueJump];
}

- (void)continueJump {
    if (!_jumpTarget) return;
    if ([self revealMessage:_jumpTarget]) { _jumpTarget = 0; return; }
    MGMessage *oldest = MGFirst(_messages);
    if (_reachedEnd || _jumpPages-- <= 0 || (oldest && oldest.messageId < _jumpTarget)) {
        _jumpTarget = 0;
        NSBeep();   // слишком далеко или удалено
        return;
    }
    [self loadHistoryFrom:oldest.messageId initial:NO attempt:9];
}

- (BOOL)revealMessage:(long long)mid {
    MGMessage *m = [_byId objectForKey:@(mid)];
    NSUInteger row = m ? [_rows indexOfObjectIdenticalTo:m] : NSNotFound;
    if (row == NSNotFound) return NO;
    NSRect rr = [_table rectOfRow:row];
    NSClipView *clip = [_scroll contentView];
    CGFloat visH = clip.bounds.size.height;
    CGFloat y = MAX(0, MIN(NSMidY(rr) - visH / 2, _table.frame.size.height - visH));
    [clip scrollToPoint:NSMakePoint(0, y)];
    [_scroll reflectScrolledClipView:clip];
    m.flashUntil = [NSDate timeIntervalSinceReferenceDate] + 1.4;
    [self reloadMessage:m];
    [self performSelector:@selector(reloadMessage:) withObject:m afterDelay:1.5];
    return YES;
}

#pragma mark Mentions

- (void)openMentionURL:(NSURL *)url {
    NSString *rest = [[url.absoluteString substringFromIndex:url.scheme.length + 1] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
    MGTDClient *client = [MGTDClient shared];
    void (^open)(NSDictionary *) = ^(NSDictionary *r) {
        if (MGIsError(r)) { NSBeep(); return; }
        [[NSNotificationCenter defaultCenter] postNotificationName:MGOpenChatRequestNotification object:self
                                                          userInfo:@{@"chat_id": @(MGLong(r, @"id"))}];
    };
    if ([url.scheme isEqualToString:@"mguser"])
        [client send:@{@"@type": @"createPrivateChat", @"user_id": @([rest longLongValue]), @"force": @NO} handler:open];
    else
        [client send:@{@"@type": @"searchPublicChat", @"username": rest} handler:open];
}

- (void)updateMentionButton:(MGChat *)c {
    _mentionButton.count = c.mentionCount;
    _mentionButton.hidden = c.mentionCount <= 0;
    [_mentionButton setNeedsDisplay:YES];
}

// Самое старое непрочитанное упоминание: показываем и отмечаем прочитанным
- (void)jumpToMention:(id)sender {
    long long cid = _chatId;
    if (!cid) return;
    [[MGTDClient shared] send:@{@"@type": @"searchChatMessages", @"chat_id": @(cid), @"query": @"",
                                @"from_message_id": @0, @"offset": @0, @"limit": @100,
                                @"filter": @{@"@type": @"searchMessagesFilterUnreadMention"}}
                      handler:^(NSDictionary *r) {
        if (cid != self->_chatId || MGIsError(r)) return;
        NSDictionary *last = [MGArray(r, @"messages") lastObject];
        if (!last) {
            [[MGTDClient shared] send:@{@"@type": @"readAllChatMentions", @"chat_id": @(cid)}];
            return;
        }
        long long mid = MGLong(last, @"id");
        [[MGTDClient shared] send:@{@"@type": @"viewMessages", @"chat_id": @(cid), @"message_ids": @[@(mid)], @"force_read": @YES}];
        [self jumpToMessage:mid pages:30];
    }];
}

// «@запрос» перед курсором (только в группах)
- (void)updateMentionQuery {
    MGChat *c = [[MGStore shared] chatWithId:_chatId];
    NSRange sel = _input.selectedRange;
    NSString *s = _input.string;
    if (c.kind != MGChatKindGroup || sel.length || sel.location > s.length) { [self hideMentions]; return; }
    NSUInteger i = sel.location;
    while (i > 0) {
        unichar ch = [s characterAtIndex:i - 1];
        if ([[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:ch]) break;
        i--;
        if (ch == '@') break;
    }
    if (i >= sel.location || [s characterAtIndex:i] != '@' || (i > 0 && ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[s characterAtIndex:i - 1]])) {
        [self hideMentions];
        return;
    }
    _mentionRange = NSMakeRange(i, sel.location - i);
    NSString *query = [s substringWithRange:NSMakeRange(i + 1, sel.location - i - 1)];
    NSUInteger gen = ++_mentionQueryGen;
    long long cid = _chatId;
    [[MGTDClient shared] send:@{@"@type": @"searchChatMembers", @"chat_id": @(cid), @"query": query, @"limit": @20}
                      handler:^(NSDictionary *r) {
        if (gen != self->_mentionQueryGen || cid != self->_chatId || MGIsError(r)) return;
        MGStore *store = [MGStore shared];
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *mem in MGArray(r, @"members")) {
            NSDictionary *sid = MGDict(mem, @"member_id");
            if (![MGType(sid) isEqualToString:@"messageSenderUser"]) continue;
            long long uid = MGLong(sid, @"user_id");
            if (uid == store.myUserId) continue;
            MGUser *u = [store userWithId:uid];
            if (!u) continue;
            [items addObject:@{@"user_id": @(uid), @"name": u.fullName ?: @"", @"username": u.username ?: @""}];
            if (items.count == 6) break;
        }
        if (!items.count) { [self hideMentions]; return; }
        self->_mentionList.items = items;
        self->_mentionList.hidden = NO;
        [self positionMentionList];
    }];
}

- (void)positionMentionList {
    if ([_mentionList isHidden]) return;
    CGFloat h = [MGMentionList heightForCount:_mentionList.items.count];
    CGFloat w = MIN(320, _view.bounds.size.width - 60);
    _mentionList.frame = NSMakeRect(48, _inputBarHeight - 4, w, h);
    [_mentionList setNeedsDisplay:YES];
}

- (void)hideMentions {
    _mentionQueryGen++;
    _mentionList.hidden = YES;
}

- (void)pickMention:(NSDictionary *)item {
    if (!item || NSMaxRange(_mentionRange) > _input.string.length) { [self hideMentions]; return; }
    NSString *username = item[@"username"];
    NSDictionary *plain = @{NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: [NSColor textColor]};
    NSMutableAttributedString *ins;
    if ([username length]) {
        ins = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"@%@ ", username] attributes:plain];
    } else {
        // Без username — упоминание по имени, ссылкой на пользователя
        NSString *name = [item[@"name"] length] ? item[@"name"] : MGL(@"пользователь");
        ins = [[NSMutableAttributedString alloc] initWithString:name attributes:
               @{NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: MGThemeAccent(),
                 MGMentionUserAttribute: item[@"user_id"]}];
        [ins appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:plain]];
    }
    if ([_input shouldChangeTextInRange:_mentionRange replacementString:ins.string]) {
        [_input.textStorage replaceCharactersInRange:_mentionRange withAttributedString:ins];
        [_input didChangeText];
        [_input setSelectedRange:NSMakeRange(_mentionRange.location + ins.length, 0)];
    }
    [_input setTypingAttributes:plain];
    [self hideMentions];
}

@end
