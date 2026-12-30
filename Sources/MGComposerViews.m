//
//  MGComposerViews.m
//

#import "MGComposerViews.h"
#import "MGUtil.h"
#import "MGTheme.h"
#import "MGCells.h"

static NSParagraphStyle *MGTruncLeft(void) {
    static NSMutableParagraphStyle *p;
    if (!p) { p = [NSMutableParagraphStyle new]; p.lineBreakMode = NSLineBreakByTruncatingTail; }
    return p;
}

#pragma mark - Reply panel

@implementation MGReplyPanel {
    NSButton *_close;
}

- (id)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f])) {
        _close = [[NSButton alloc] initWithFrame:NSMakeRect(f.size.width - 30, floor((f.size.height - 18) / 2), 18, 18)];
        _close.bordered = NO;
        _close.image = [NSImage imageNamed:NSImageNameStopProgressFreestandingTemplate];
        [_close.cell setImageScaling:NSImageScaleProportionallyDown];
        _close.autoresizingMask = NSViewMinXMargin;
        _close.toolTip = MGL(@"Не отвечать (Esc)");
        _close.target = self; _close.action = @selector(closeClicked:);
        [self addSubview:_close];
    }
    return self;
}

- (void)closeClicked:(id)sender {
    if (self.target && self.closeAction) [NSApp sendAction:self.closeAction to:self.target from:self];
}

- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    CGFloat x = 54;   // по левому краю поля ввода
    NSRect bar = NSMakeRect(x, 4, 2, b.size.height - 6);
    [MGThemeAccent() setFill];
    [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1 yRadius:1] fill];
    CGFloat w = b.size.width - x - 10 - 40;
    NSString *title = [NSString stringWithFormat:MGL(@"Ответ %@"), self.name ?: @""];
    [title drawWithRect:NSMakeRect(x + 9, b.size.height - 18, w, 15) options:NSStringDrawingUsesLineFragmentOrigin
             attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:11], NSForegroundColorAttributeName: MGThemeAccent(),
                          NSParagraphStyleAttributeName: MGTruncLeft()}];
    NSString *t = [[self.text ?: @"" componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
    [t drawWithRect:NSMakeRect(x + 9, 3, w, 15) options:NSStringDrawingUsesLineFragmentOrigin
         attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.42 alpha:1],
                      NSParagraphStyleAttributeName: MGTruncLeft()}];
}

@end

#pragma mark - Mention list

static const CGFloat kRowH = 22;

@implementation MGMentionList

+ (CGFloat)heightForCount:(NSUInteger)n { return MIN(n, 6) * kRowH + 8; }

- (BOOL)isFlipped { return YES; }

- (void)setItems:(NSArray *)items {
    _items = [items copy];
    _selected = 0;
    [self setNeedsDisplay:YES];
}

- (void)moveBy:(NSInteger)d {
    if (!_items.count) return;
    NSInteger n = MIN((NSInteger)_items.count, 6);
    _selected = (_selected + d + n) % n;
    [self setNeedsDisplay:YES];
}

- (NSDictionary *)selectedItem {
    return _selected >= 0 && _selected < (NSInteger)_items.count ? _items[_selected] : nil;
}

- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:b xRadius:6 yRadius:6];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.25];
    sh.shadowBlurRadius = 4; sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [[NSColor colorWithCalibratedWhite:1 alpha:0.98] setFill];
    [bg fill];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor colorWithCalibratedWhite:0 alpha:0.18] setStroke];
    [bg stroke];

    NSInteger n = MIN((NSInteger)_items.count, 6);
    for (NSInteger i = 0; i < n; i++) {
        NSDictionary *it = _items[i];
        NSRect row = NSMakeRect(4, 4 + i * kRowH, self.bounds.size.width - 8, kRowH);
        BOOL sel = i == _selected;
        if (sel) {
            [[NSColor alternateSelectedControlColor] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:row xRadius:4 yRadius:4] fill];
        }
        NSString *name = it[@"name"] ?: @"";
        NSString *user = [it[@"username"] length] ? [@"@" stringByAppendingString:it[@"username"]] : @"";
        NSDictionary *na = @{NSFontAttributeName: [NSFont systemFontOfSize:13],
                             NSForegroundColorAttributeName: sel ? [NSColor whiteColor] : [NSColor controlTextColor],
                             NSParagraphStyleAttributeName: MGTruncLeft()};
        NSDictionary *ua = @{NSFontAttributeName: [NSFont systemFontOfSize:12],
                             NSForegroundColorAttributeName: sel ? [NSColor colorWithCalibratedWhite:1 alpha:0.8] : [NSColor disabledControlTextColor]};
        NSSize us = [user sizeWithAttributes:ua];
        CGFloat nameW = row.size.width - 16 - (us.width ? us.width + 10 : 0);
        [name drawWithRect:NSMakeRect(NSMinX(row) + 8, NSMinY(row) + 3, nameW, 17) options:NSStringDrawingUsesLineFragmentOrigin attributes:na];
        if (us.width) [user drawAtPoint:NSMakePoint(NSMaxX(row) - 8 - us.width, NSMinY(row) + 4) withAttributes:ua];
    }
}

- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }

- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    NSInteger i = (NSInteger)floor((p.y - 4) / kRowH);
    if (i < 0 || i >= MIN((NSInteger)_items.count, 6)) return;
    _selected = i;
    [self setNeedsDisplay:YES];
    if (self.target && self.pickAction) [NSApp sendAction:self.pickAction to:self.target from:_items[i]];
}

@end

#pragma mark - Jump button

@implementation MGJumpButton

+ (Class)cellClass { return [NSActionCell class]; }   // без ячейки NSControl не хранит target/action

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }

- (void)drawRect:(NSRect)dirty {
    NSRect c = NSMakeRect(3, 9, 34, 34);
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:c];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.3];
    sh.shadowBlurRadius = 3; sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [[NSColor whiteColor] setFill];
    [circle fill];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor colorWithCalibratedWhite:0 alpha:0.15] setStroke];
    [circle stroke];
    NSDictionary *a = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:17], NSForegroundColorAttributeName: MGThemeAccent()};
    NSString *g = self.glyph ?: @"@";
    NSSize gs = [g sizeWithAttributes:a];
    [g drawAtPoint:NSMakePoint(NSMidX(c) - gs.width / 2, NSMidY(c) - gs.height / 2) withAttributes:a];
    if (self.count > 0) {
        NSString *n = self.count > 99 ? @"99+" : [NSString stringWithFormat:@"%d", self.count];
        CGFloat bw = MGAquaBadgeWidth(n);
        MGAquaBadge(NSMakeRect(NSMidX(c) - bw / 2, 0, bw, 16), n, NO, NO);
    }
}

- (void)mouseDown:(NSEvent *)e {
    [self sendAction:self.action to:self.target];
}

@end
