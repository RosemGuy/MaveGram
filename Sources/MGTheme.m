//
//  MGTheme.m
//

#import "MGTheme.h"
#import "MGUtil.h"

NSString *const MGThemeChangedNotification = @"MGThemeChanged";
NSString *const MGTextRoleAttribute = @"MGTextRole";
static NSString *const kThemeDefaultsKey = @"Theme";

typedef struct {
    __unsafe_unretained NSString *name;
    BOOL dark;
    CGFloat noise;
    CGFloat window[3], sidebar[3], list[3], chat[3], bar[3];
    CGFloat accent[3], text[3], dim[3];
    CGFloat out[3], outText[3], outDim[3];
    CGFloat in[3], inText[3], inDim[3];
} MGPalette;

// Все темы светлые: окно остаётся стандартным Aqua, меняются только фон переписки
// и цвет реплик — как настройка «цвет реплик» в iChat.
// Поля: name, dark, noise, window, sidebar, list, chat, bar, accent, text, dim, out, outText, outDim, in, inText, inDim
#define MG_CHROME {0.93, 0.93, 0.93}, {0.87, 0.89, 0.92}, {1, 1, 1}
static const MGPalette kPalettes[] = {
    { @"Аква", NO, 0.012, MG_CHROME, {0.98, 0.98, 0.98}, {0.88, 0.88, 0.88},
      {0.20, 0.48, 0.92}, {0.10, 0.10, 0.11}, {0.45, 0.46, 0.49},
      {0.27, 0.56, 0.97}, {1.00, 1.00, 1.00}, {0.86, 0.92, 1.00},
      {0.90, 0.90, 0.91}, {0.10, 0.10, 0.11}, {0.52, 0.53, 0.56} },
    { @"Графит", NO, 0.012, MG_CHROME, {0.97, 0.97, 0.97}, {0.88, 0.88, 0.88},
      {0.40, 0.45, 0.52}, {0.10, 0.10, 0.11}, {0.45, 0.46, 0.49},
      {0.52, 0.56, 0.62}, {1.00, 1.00, 1.00}, {0.90, 0.92, 0.95},
      {0.91, 0.91, 0.92}, {0.10, 0.10, 0.11}, {0.52, 0.53, 0.56} },
    { @"Лайм", NO, 0.012, MG_CHROME, {0.98, 0.98, 0.98}, {0.88, 0.88, 0.88},
      {0.22, 0.60, 0.25}, {0.10, 0.10, 0.11}, {0.45, 0.46, 0.49},
      {0.36, 0.76, 0.36}, {1.00, 1.00, 1.00}, {0.88, 0.98, 0.88},
      {0.90, 0.90, 0.91}, {0.10, 0.10, 0.11}, {0.52, 0.53, 0.56} },
    { @"Лаванда", NO, 0.012, MG_CHROME, {0.975, 0.97, 0.985}, {0.88, 0.88, 0.88},
      {0.47, 0.34, 0.82}, {0.10, 0.10, 0.11}, {0.45, 0.46, 0.49},
      {0.58, 0.44, 0.88}, {1.00, 1.00, 1.00}, {0.92, 0.88, 1.00},
      {0.92, 0.91, 0.94}, {0.10, 0.10, 0.11}, {0.52, 0.53, 0.56} },
    { @"Бумага", NO, 0.03, MG_CHROME, {0.95, 0.93, 0.88}, {0.88, 0.88, 0.88},
      {0.55, 0.38, 0.18}, {0.18, 0.14, 0.10}, {0.50, 0.45, 0.38},
      {0.97, 0.90, 0.72}, {0.20, 0.15, 0.08}, {0.58, 0.50, 0.36},
      {1.00, 1.00, 1.00}, {0.18, 0.14, 0.10}, {0.55, 0.52, 0.48} },
};
static const NSInteger kPaletteCount = sizeof(kPalettes) / sizeof(kPalettes[0]);

static NSInteger gThemeIndex = -1;

static const MGPalette *P(void) {
    if (gThemeIndex < 0) {
        NSInteger i = [[NSUserDefaults standardUserDefaults] integerForKey:kThemeDefaultsKey];
        gThemeIndex = (i >= 0 && i < kPaletteCount) ? i : 0;
    }
    return &kPalettes[gThemeIndex];
}

static NSColor *C(const CGFloat c[3]) {
    return [NSColor colorWithCalibratedRed:c[0] green:c[1] blue:c[2] alpha:1];
}

NSArray *MGThemeNames(void) {
    NSMutableArray *a = [NSMutableArray array];
    for (NSInteger i = 0; i < kPaletteCount; i++) [a addObject:MGL(kPalettes[i].name)];
    return a;
}

NSInteger MGThemeIndex(void) { P(); return gThemeIndex; }

static NSMutableDictionary *gTextureCache;

void MGThemeSetIndex(NSInteger index) {
    if (index < 0 || index >= kPaletteCount || index == MGThemeIndex()) return;
    gThemeIndex = index;
    [gTextureCache removeAllObjects];
    [[NSUserDefaults standardUserDefaults] setInteger:index forKey:kThemeDefaultsKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGThemeChangedNotification object:nil];
}

BOOL MGThemeIsDark(void) { return P()->dark; }

#pragma mark - Texture

static NSImage *MGNoiseImage(NSColor *base, CGFloat amount) {
    const int S = 128;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:S pixelsHigh:S
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
        bytesPerRow:S * 4 bitsPerPixel:32];
    NSColor *b = [base colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    unsigned char *px = [rep bitmapData];
    srandom(42);   // одинаковая фактура при каждом запуске
    for (int i = 0; i < S * S; i++) {
        CGFloat n = ((random() % 1000) / 1000.0 - 0.5) * 2 * amount;
        // лёгкие горизонтальные «волокна» как у льна
        if ((i / S) % 3 == 0) n += amount * 0.25;
        px[i * 4 + 0] = (unsigned char)(MAX(0, MIN(1, b.redComponent + n)) * 255);
        px[i * 4 + 1] = (unsigned char)(MAX(0, MIN(1, b.greenComponent + n)) * 255);
        px[i * 4 + 2] = (unsigned char)(MAX(0, MIN(1, b.blueComponent + n)) * 255);
        px[i * 4 + 3] = 255;
    }
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(S, S)];
    [img addRepresentation:rep];
    return img;
}

static NSColor *MGTexture(NSString *key, const CGFloat c[3], CGFloat noiseScale) {
    if (!gTextureCache) gTextureCache = [NSMutableDictionary new];
    NSColor *col = [gTextureCache objectForKey:key];
    if (!col) {
        col = [NSColor colorWithPatternImage:MGNoiseImage(C(c), P()->noise * noiseScale)];
        [gTextureCache setObject:col forKey:key];
    }
    return col;
}

#pragma mark - Colors

NSColor *MGThemeWindow(void) { return C(P()->window); }
NSColor *MGThemeSidebar(void) { return MGTexture(@"sidebar", P()->sidebar, 1.0); }
NSColor *MGThemeList(void) { return MGTexture(@"list", P()->list, 0.5); }
NSColor *MGThemeChatBackground(void) { return MGTexture(@"chat", P()->chat, 1.0); }
NSColor *MGThemeAccent(void) { return C(P()->accent); }
NSColor *MGThemeAccentLight(void) { return [C(P()->accent) highlightWithLevel:0.35]; }
NSColor *MGThemeText(void) { return C(P()->text); }
NSColor *MGThemeTextSecondary(void) { return C(P()->dim); }
NSColor *MGThemeLink(void) { return P()->dark ? [C(P()->accent) highlightWithLevel:0.45] : [C(P()->accent) shadowWithLevel:0.1]; }
NSColor *MGThemeSeparator(void) {
    return P()->dark ? [NSColor colorWithCalibratedWhite:0 alpha:0.45] : [NSColor colorWithCalibratedWhite:0 alpha:0.12];
}

NSColor *MGThemeBubble(BOOL outgoing, BOOL top) {
    NSColor *c = C(outgoing ? P()->out : P()->in);
    return top ? [c highlightWithLevel:P()->dark ? 0.10 : 0.30] : [c shadowWithLevel:P()->dark ? 0.12 : 0.04];
}
NSColor *MGThemeBubbleStroke(BOOL outgoing) {
    NSColor *c = C(outgoing ? P()->out : P()->in);
    return P()->dark ? [c shadowWithLevel:0.45] : [c shadowWithLevel:0.22];
}
NSColor *MGThemeBubbleText(BOOL outgoing) { return C(outgoing ? P()->outText : P()->inText); }
NSColor *MGThemeBubbleDim(BOOL outgoing) { return C(outgoing ? P()->outDim : P()->inDim); }
NSColor *MGThemeSidebarText(void) { return P()->dark ? C(P()->dim) : [NSColor colorWithCalibratedWhite:0.32 alpha:1]; }
NSColor *MGThemeShadowColor(void) {
    return P()->dark ? [NSColor colorWithCalibratedWhite:0 alpha:0.6] : [NSColor colorWithCalibratedWhite:1 alpha:0.8];
}

NSAttributedString *MGThemeApplyRoles(NSAttributedString *s, BOOL outgoing) {
    NSMutableAttributedString *m = [s mutableCopy];
    NSColor *body = MGThemeBubbleText(outgoing), *dim = MGThemeBubbleDim(outgoing);
    NSColor *accent = outgoing && !P()->dark && P()->out[2] > 0.9 ? [NSColor whiteColor] : MGThemeLink();
    [m enumerateAttribute:MGTextRoleAttribute inRange:NSMakeRange(0, m.length) options:0
               usingBlock:^(id role, NSRange r, BOOL *stop) {
        NSColor *c = body;
        if ([role isEqual:@"dim"]) c = dim;
        else if ([role isEqual:@"accent"]) c = accent;
        [m addAttribute:NSForegroundColorAttributeName value:c range:r];
    }];
    return m;
}

#pragma mark - Primitives

void MGThemeGloss(NSBezierPath *path, NSColor *top, NSColor *bottom, CGFloat glossAlpha) {
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:top endingColor:bottom];
    [g drawInBezierPath:path angle:[[NSView focusView] isFlipped] ? 90 : -90];
    if (glossAlpha <= 0) return;
    // Блик на верхней половине — «стекло» как в 10.8
    NSRect b = path.bounds;
    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    NSRect upper = NSMakeRect(b.origin.x, b.origin.y, b.size.width, b.size.height * 0.5);
    if (![[NSView focusView] isFlipped]) upper.origin.y = NSMidY(b);
    NSGradient *gl = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:1 alpha:glossAlpha]
                                                   endingColor:[NSColor colorWithCalibratedWhite:1 alpha:glossAlpha * 0.15]];
    [gl drawInRect:upper angle:[[NSView focusView] isFlipped] ? 90 : -90];
    [NSGraphicsContext restoreGraphicsState];
}

void MGThemeInnerShadow(NSBezierPath *path, CGFloat blur, CGFloat alpha) {
    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:alpha];
    sh.shadowBlurRadius = blur;
    sh.shadowOffset = NSMakeSize(0, -1);   // смещение NSShadow не зависит от flipped: всегда вниз
    [sh set];
    NSBezierPath *outer = [NSBezierPath bezierPathWithRect:NSInsetRect(path.bounds, -40, -40)];
    [outer appendBezierPath:[path bezierPathByReversingPath]];
    [[NSColor blackColor] setFill];
    [outer fill];
    [NSGraphicsContext restoreGraphicsState];
}

void MGThemeInset(NSRect rect, CGFloat radius) {
    BOOL dark = P()->dark;
    BOOL flipped = [[NSView focusView] isFlipped];
    // Светлая кромка снизу — «вдавлено в панель»
    NSRect hl = NSOffsetRect(rect, 0, flipped ? 1 : -1);
    [[NSColor colorWithCalibratedWhite:1 alpha:dark ? 0.07 : 0.6] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:hl xRadius:radius yRadius:radius] fill];
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
    [(dark ? [NSColor colorWithCalibratedWhite:0 alpha:0.35] : [NSColor whiteColor]) setFill];
    [p fill];
    MGThemeInnerShadow(p, 3, dark ? 0.75 : 0.35);
    [[NSColor colorWithCalibratedWhite:0 alpha:dark ? 0.5 : 0.25] setStroke];
    [p setLineWidth:1];
    [p stroke];
}

void MGThemeEmbossedText(NSString *s, NSRect rect, NSDictionary *attrs) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = MGThemeShadowColor();
    sh.shadowBlurRadius = 0;
    // тёмные темы — чёрная тень снизу (выпукло), светлые — белая снизу (тиснение)
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [s drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs];
    [NSGraphicsContext restoreGraphicsState];
}

static NSDictionary *MGBadgeAttrs(NSColor *c) {
    return @{NSFontAttributeName: [NSFont boldSystemFontOfSize:11], NSForegroundColorAttributeName: c};
}

CGFloat MGThemeBadgeWidth(NSString *text) {
    return MAX(18, ceil([text sizeWithAttributes:MGBadgeAttrs([NSColor whiteColor])].width) + 11);
}

void MGThemeBadge(NSRect rect, NSString *text, BOOL muted, BOOL onAccent) {
    CGFloat r = rect.size.height / 2;
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:r yRadius:r];
    NSColor *base = onAccent ? [NSColor whiteColor]
                  : (muted ? (P()->dark ? [NSColor colorWithCalibratedWhite:0.42 alpha:1] : [NSColor colorWithCalibratedWhite:0.66 alpha:1])
                           : C(P()->accent));
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.45];
    sh.shadowBlurRadius = 2;
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [base setFill];
    [p fill];
    [NSGraphicsContext restoreGraphicsState];
    MGThemeGloss(p, [base highlightWithLevel:0.25], [base shadowWithLevel:0.15], 0.35);
    NSColor *tc = onAccent ? C(P()->accent) : [NSColor whiteColor];
    NSDictionary *a = MGBadgeAttrs(tc);
    NSSize s = [text sizeWithAttributes:a];
    [text drawAtPoint:NSMakePoint(NSMidX(rect) - s.width / 2, NSMidY(rect) - s.height / 2) withAttributes:a];
}

void MGThemeBevelLine(NSRect rect, BOOL vertical) {
    BOOL dark = P()->dark;
    [[NSColor colorWithCalibratedWhite:0 alpha:dark ? 0.6 : 0.22] setFill];
    NSRectFill(vertical ? NSMakeRect(rect.origin.x, rect.origin.y, 1, rect.size.height)
                        : NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width, 1));
    [[NSColor colorWithCalibratedWhite:1 alpha:dark ? 0.06 : 0.7] setFill];
    NSRectFill(vertical ? NSMakeRect(rect.origin.x + 1, rect.origin.y, 1, rect.size.height)
                        : NSMakeRect(rect.origin.x, rect.origin.y + 1, rect.size.width, 1));
}

void MGThemeBarBackground(NSRect rect, BOOL lineAtBottom) {
    NSColor *bar = C(P()->bar);
    BOOL dark = P()->dark;
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:
        [bar highlightWithLevel:dark ? 0.10 : 0.45], 0.0,
        [bar highlightWithLevel:dark ? 0.03 : 0.15], 0.5,
        bar, 0.51,
        [bar shadowWithLevel:dark ? 0.15 : 0.06], 1.0, nil];
    [g drawInRect:rect angle:[[NSView focusView] isFlipped] ? 90 : -90];
    BOOL flipped = [[NSView focusView] isFlipped];
    // верхняя светлая кромка и нижняя тёмная линия
    CGFloat topY = flipped ? NSMinY(rect) : NSMaxY(rect) - 1;
    CGFloat botY = flipped ? NSMaxY(rect) - 1 : NSMinY(rect);
    [[NSColor colorWithCalibratedWhite:1 alpha:dark ? 0.10 : 0.8] setFill];
    NSRectFill(NSMakeRect(rect.origin.x, topY, rect.size.width, 1));
    if (lineAtBottom) {
        [[NSColor colorWithCalibratedWhite:0 alpha:dark ? 0.7 : 0.3] setFill];
        NSRectFill(NSMakeRect(rect.origin.x, botY, rect.size.width, 1));
    }
}

void MGThemeSelection(NSRect rect) {
    NSColor *a = C(P()->accent);
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[a highlightWithLevel:0.18] endingColor:[a shadowWithLevel:0.18]];
    [g drawInRect:rect angle:[[NSView focusView] isFlipped] ? 90 : -90];
    BOOL flipped = [[NSView focusView] isFlipped];
    [[NSColor colorWithCalibratedWhite:1 alpha:0.25] setFill];
    NSRectFill(NSMakeRect(rect.origin.x, flipped ? NSMinY(rect) : NSMaxY(rect) - 1, rect.size.width, 1));
    [[NSColor colorWithCalibratedWhite:0 alpha:0.35] setFill];
    NSRectFill(NSMakeRect(rect.origin.x, flipped ? NSMaxY(rect) - 1 : NSMinY(rect), rect.size.width, 1));
}

void MGThemePill(NSRect rect) {
    CGFloat r = rect.size.height / 2;
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:r yRadius:r];
    BOOL dark = P()->dark;
    NSColor *top = dark ? [NSColor colorWithCalibratedWhite:0 alpha:0.35] : [NSColor colorWithCalibratedWhite:0 alpha:0.18];
    NSColor *bot = dark ? [NSColor colorWithCalibratedWhite:0 alpha:0.5] : [NSColor colorWithCalibratedWhite:0 alpha:0.28];
    MGThemeGloss(p, top, bot, 0.08);
    [[NSColor colorWithCalibratedWhite:1 alpha:dark ? 0.08 : 0.35] setStroke];
    [p stroke];
}

#pragma mark - Glyphs

static NSBezierPath *MGCircle(CGFloat cx, CGFloat cy, CGFloat r) {
    return [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - r, cy - r, r * 2, r * 2)];
}

void MGThemeDrawGlyph(MGGlyph g, NSRect rect, NSColor *color) {
    // Рисуем в системе 0..20 (y вверх), масштабируем в rect
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t = [NSAffineTransform transform];
    BOOL flipped = [[NSView focusView] isFlipped];
    [t translateXBy:rect.origin.x yBy:flipped ? NSMaxY(rect) : rect.origin.y];
    [t scaleXBy:rect.size.width / 20.0 yBy:(flipped ? -1 : 1) * rect.size.height / 20.0];
    [t concat];
    [color setFill];
    [color setStroke];
    NSBezierPath *p = [NSBezierPath bezierPath];
    p.lineWidth = 1.8;
    p.lineCapStyle = NSRoundLineCapStyle;
    p.lineJoinStyle = NSRoundLineJoinStyle;
    switch (g) {
        case MGGlyphChats: {
            NSBezierPath *b = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1.5, 6, 13, 10) xRadius:4 yRadius:4];
            [b moveToPoint:NSMakePoint(4, 7)]; [b lineToPoint:NSMakePoint(3, 3)]; [b lineToPoint:NSMakePoint(8, 6.5)];
            [b fill];
            NSBezierPath *b2 = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(8, 2.5, 10.5, 8) xRadius:3.5 yRadius:3.5];
            b2.lineWidth = 1.5; [b2 stroke];
            break;
        }
        case MGGlyphPerson:
            [MGCircle(10, 13.5, 4) fill];
            [p appendBezierPathWithOvalInRect:NSMakeRect(3.5, -3, 13, 12)];
            [NSGraphicsContext saveGraphicsState];
            [[NSBezierPath bezierPathWithRect:NSMakeRect(0, 1.5, 20, 20)] addClip];
            [p fill];
            [NSGraphicsContext restoreGraphicsState];
            break;
        case MGGlyphGroup:
            [MGCircle(7, 13, 3.3) fill];
            [MGCircle(14, 13.5, 2.8) fill];
            [NSGraphicsContext saveGraphicsState];
            [[NSBezierPath bezierPathWithRect:NSMakeRect(0, 2, 20, 20)] addClip];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(1.5, -2, 11, 10)] fill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(10, -1, 9, 9)] fill];
            [NSGraphicsContext restoreGraphicsState];
            break;
        case MGGlyphChannel:
            [p moveToPoint:NSMakePoint(3, 8)];
            [p lineToPoint:NSMakePoint(3, 12)];
            [p lineToPoint:NSMakePoint(7, 12)];
            [p lineToPoint:NSMakePoint(15, 17)];
            [p lineToPoint:NSMakePoint(15, 3)];
            [p lineToPoint:NSMakePoint(7, 8)];
            [p closePath];
            [p fill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(5, 3, 3, 6) xRadius:1 yRadius:1] fill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(16.5, 8.5, 2.2, 3) xRadius:1 yRadius:1] fill];
            break;
        case MGGlyphUnread: {
            NSBezierPath *e = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(2, 4, 16, 12) xRadius:2.5 yRadius:2.5];
            e.lineWidth = 1.6; [e stroke];
            [p moveToPoint:NSMakePoint(3, 14.5)]; [p lineToPoint:NSMakePoint(10, 9)]; [p lineToPoint:NSMakePoint(17, 14.5)];
            p.lineWidth = 1.6; [p stroke];
            break;
        }
        case MGGlyphGear: {
            for (int i = 0; i < 8; i++) {
                NSBezierPath *tooth = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(8.6, 15, 2.8, 4.2) xRadius:0.8 yRadius:0.8];
                NSAffineTransform *r = [NSAffineTransform transform];
                [r translateXBy:10 yBy:10]; [r rotateByDegrees:i * 45]; [r translateXBy:-10 yBy:-10];
                [tooth transformUsingAffineTransform:r];
                [tooth fill];
            }
            NSBezierPath *ring = MGCircle(10, 10, 6.3);
            [ring appendBezierPath:[MGCircle(10, 10, 2.6) bezierPathByReversingPath]];
            [ring fill];
            break;
        }
        case MGGlyphSearch: {
            NSBezierPath *c = MGCircle(8.5, 11.5, 5.2);
            c.lineWidth = 2; [c stroke];
            p.lineWidth = 2.6;
            [p moveToPoint:NSMakePoint(12.3, 7.6)]; [p lineToPoint:NSMakePoint(17, 3)];
            [p stroke];
            break;
        }
        case MGGlyphClip:
            p.lineWidth = 1.7;
            [p moveToPoint:NSMakePoint(13.5, 9)];
            [p lineToPoint:NSMakePoint(8.2, 3.7)];
            [p appendBezierPathWithArcWithCenter:NSMakePoint(6, 5.9) radius:3.1 startAngle:-45 endAngle:135];
            [p lineToPoint:NSMakePoint(13.6, 15.8)];
            [p appendBezierPathWithArcWithCenter:NSMakePoint(15.4, 14) radius:2.5 startAngle:135 endAngle:-45 clockwise:YES];
            [p lineToPoint:NSMakePoint(7.5, 8)];
            [p stroke];
            break;
        case MGGlyphSmile: {
            NSBezierPath *c = MGCircle(10, 10, 7.6);
            c.lineWidth = 1.7; [c stroke];
            [MGCircle(7.3, 12, 1.2) fill];
            [MGCircle(12.7, 12, 1.2) fill];
            [p appendBezierPathWithArcWithCenter:NSMakePoint(10, 9.3) radius:4 startAngle:200 endAngle:340];
            p.lineWidth = 1.6; [p stroke];
            break;
        }
        case MGGlyphSend:
            [p moveToPoint:NSMakePoint(3, 10)];
            [p lineToPoint:NSMakePoint(17, 3)];
            [p lineToPoint:NSMakePoint(13.5, 17)];
            [p lineToPoint:NSMakePoint(10, 11.5)];
            [p closePath];
            [p fill];
            break;
        case MGGlyphPalette: {
            NSBezierPath *pal = MGCircle(10, 10, 8);
            [pal appendBezierPath:[MGCircle(13.5, 6.5, 2) bezierPathByReversingPath]];
            [pal fill];
            NSColor *hole = [NSColor colorWithCalibratedWhite:0 alpha:0.35];
            [hole setFill];
            [MGCircle(6, 11, 1.4) fill]; [MGCircle(9, 15, 1.4) fill]; [MGCircle(13.5, 13.5, 1.4) fill];
            break;
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

#pragma mark - Glyph button

@implementation MGGlyphButton {
    BOOL _pressed;
}

+ (MGGlyphButton *)buttonWithGlyph:(MGGlyph)g style:(MGGlyphButtonStyle)s frame:(NSRect)f target:(id)t action:(SEL)a {
    MGGlyphButton *b = [[MGGlyphButton alloc] initWithFrame:f];
    b.glyph = g; b.style = s; b.target = t; b.action = a;
    return b;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }

- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (self.style == MGGlyphButtonRound) {
        NSRect c = NSInsetRect(b, 1.5, 1.5);
        NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:c];
        NSColor *a = MGThemeAccent();
        if (_pressed) a = [a shadowWithLevel:0.2];
        [NSGraphicsContext saveGraphicsState];
        NSShadow *sh = [NSShadow new];
        sh.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.5];
        sh.shadowBlurRadius = 2.5; sh.shadowOffset = NSMakeSize(0, -1);
        [sh set];
        [a setFill]; [p fill];
        [NSGraphicsContext restoreGraphicsState];
        MGThemeGloss(p, [a highlightWithLevel:0.3], [a shadowWithLevel:0.2], 0.45);
        [[a shadowWithLevel:0.45] setStroke]; [p stroke];
        CGFloat s = floor(c.size.width * 0.5);
        MGThemeDrawGlyph(self.glyph, NSMakeRect(NSMidX(c) - s / 2 + 1, NSMidY(c) - s / 2, s, s), [NSColor whiteColor]);
        return;
    }
    if (_pressed) {
        [[NSColor colorWithCalibratedWhite:MGThemeIsDark() ? 1 : 0 alpha:0.12] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 1, 1) xRadius:6 yRadius:6] fill];
    }
    CGFloat s = floor(MIN(b.size.width, b.size.height) * 0.62);
    NSRect gr = NSMakeRect(floor(NSMidX(b) - s / 2), floor(NSMidY(b) - s / 2), s, s);
    // тиснение: тень на 1 px
    MGThemeDrawGlyph(self.glyph, NSOffsetRect(gr, 0, 1), MGThemeShadowColor());
    MGThemeDrawGlyph(self.glyph, gr, MGThemeTextSecondary());
}

- (void)mouseDown:(NSEvent *)e {
    _pressed = YES;
    [self setNeedsDisplay:YES];
    // Отслеживаем, пока кнопка мыши зажата
    while (YES) {
        NSEvent *ev = [self.window nextEventMatchingMask:NSLeftMouseUpMask | NSLeftMouseDraggedMask];
        NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
        BOOL inside = NSPointInRect(p, self.bounds);
        if (inside != _pressed) { _pressed = inside; [self setNeedsDisplay:YES]; }
        if (ev.type == NSLeftMouseUp) break;
    }
    if (_pressed && self.action) [NSApp sendAction:self.action to:self.target from:self];
    _pressed = NO;
    [self setNeedsDisplay:YES];
}

@end

#pragma mark - Title bar

@implementation MGTitleBarView

+ (MGTitleBarView *)installInWindow:(NSWindow *)window {
    NSView *frameView = [[window contentView] superview];
    if (!frameView) return nil;
    CGFloat h = NSHeight(frameView.bounds) - NSHeight([[window contentView] frame]);
    if (h <= 0) h = 22;
    MGTitleBarView *v = [[MGTitleBarView alloc] initWithFrame:NSMakeRect(0, NSHeight(frameView.bounds) - h,
                                                                         NSWidth(frameView.bounds), h)];
    v.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    NSButton *close = [window standardWindowButton:NSWindowCloseButton];
    // Под кнопками «светофора», над стандартной заливкой рамки
    if (close && close.superview == frameView)
        [frameView addSubview:v positioned:NSWindowBelow relativeTo:close];
    else
        [frameView addSubview:v positioned:NSWindowBelow relativeTo:nil];
    [[NSNotificationCenter defaultCenter] addObserver:v selector:@selector(redraw) name:MGThemeChangedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:v selector:@selector(redraw) name:NSWindowDidBecomeKeyNotification object:window];
    [[NSNotificationCenter defaultCenter] addObserver:v selector:@selector(redraw) name:NSWindowDidResignKeyNotification object:window];
    return v;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)redraw { [self setNeedsDisplay:YES]; }
- (void)setTitle:(NSString *)t { _title = [t copy]; [self setNeedsDisplay:YES]; }
- (void)setStatus:(NSString *)s { _status = [s copy]; [self setNeedsDisplay:YES]; }

// Клики проходят насквозь — окно перетаскивается и сворачивается двойным кликом как обычно
- (NSView *)hitTest:(NSPoint)p { return nil; }

- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    MGThemeBarBackground(b, YES);
    NSString *text = self.status.length ? [NSString stringWithFormat:@"%@ — %@", self.title ?: @"", self.status] : (self.title ?: @"");
    BOOL key = self.window.isKeyWindow;
    NSMutableParagraphStyle *ps = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    ps.alignment = NSCenterTextAlignment;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSColor *tc = MGThemeIsDark() ? MGThemeText() : [NSColor colorWithCalibratedWhite:0.2 alpha:1];
    if (!key) tc = [tc blendedColorWithFraction:0.45 ofColor:MGThemeIsDark() ? [NSColor blackColor] : [NSColor whiteColor]];
    NSDictionary *a = @{NSFontAttributeName: [NSFont titleBarFontOfSize:13], NSForegroundColorAttributeName: tc,
                        NSParagraphStyleAttributeName: ps};
    CGFloat th = 17;
    MGThemeEmbossedText(text, NSMakeRect(80, floor((b.size.height - th) / 2) - 1, b.size.width - 160, th), a);
}

@end

#pragma mark - Textured view

@implementation MGTexturedView

- (id)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f]))
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(redraw) name:MGThemeChangedNotification object:nil];
    return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)redraw { [self setNeedsDisplay:YES]; }

- (void)drawRect:(NSRect)dirty {
    NSColor *fill = self.fillBlock ? self.fillBlock() : MGThemeWindow();
    [fill setFill];
    NSRectFill(dirty);
    if (self.bevelRight) MGThemeBevelLine(NSMakeRect(NSMaxX(self.bounds) - 2, 0, 2, NSHeight(self.bounds)), YES);
    if (self.bevelTop) MGThemeBevelLine(NSMakeRect(0, self.isFlipped ? 0 : NSMaxY(self.bounds) - 2, NSWidth(self.bounds), 2), NO);
}

@end

#pragma mark - Aqua

void MGAquaBar(NSRect r, BOOL active, BOOL lineTop, BOOL lineBottom) {
    NSGradient *g = active
        ? [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.91 alpha:1]
                                        endingColor:[NSColor colorWithCalibratedWhite:0.80 alpha:1]]
        : [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.96 alpha:1]
                                        endingColor:[NSColor colorWithCalibratedWhite:0.91 alpha:1]];
    BOOL flipped = [[NSView focusView] isFlipped];
    [g drawInRect:r angle:flipped ? 90 : -90];
    NSColor *dark = [NSColor colorWithCalibratedWhite:active ? 0.58 : 0.72 alpha:1];
    NSColor *light = [NSColor colorWithCalibratedWhite:1 alpha:0.6];
    CGFloat topY = flipped ? NSMinY(r) : NSMaxY(r) - 1;
    CGFloat botY = flipped ? NSMaxY(r) - 1 : NSMinY(r);
    if (lineTop) {
        [dark setFill]; NSRectFill(NSMakeRect(NSMinX(r), topY, r.size.width, 1));
        [light setFill]; NSRectFill(NSMakeRect(NSMinX(r), flipped ? topY + 1 : topY - 1, r.size.width, 1));
    }
    if (lineBottom) { [dark setFill]; NSRectFill(NSMakeRect(NSMinX(r), botY, r.size.width, 1)); }
}

void MGAquaField(NSRect r, CGFloat radius, BOOL focused) {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.5, 0.5) xRadius:radius yRadius:radius];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowColor = [NSColor colorWithCalibratedWhite:1 alpha:0.7];
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    [[NSColor whiteColor] setFill];
    [p fill];
    [NSGraphicsContext restoreGraphicsState];
    MGThemeInnerShadow(p, 2, 0.18);
    [[NSColor colorWithCalibratedWhite:0.55 alpha:1] setStroke];
    [p setLineWidth:1];
    [p stroke];
    if (focused) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, -1, -1) xRadius:radius + 1.5 yRadius:radius + 1.5];
        [[[NSColor keyboardFocusIndicatorColor] colorWithAlphaComponent:0.6] setStroke];
        [ring setLineWidth:3];
        [ring stroke];
    }
}

static NSDictionary *MGAquaBadgeAttrs(NSColor *c) {
    return @{NSFontAttributeName: [NSFont boldSystemFontOfSize:11], NSForegroundColorAttributeName: c};
}

CGFloat MGAquaBadgeWidth(NSString *text) {
    return MAX(20, ceil([text sizeWithAttributes:MGAquaBadgeAttrs([NSColor whiteColor])].width) + 12);
}

void MGAquaBadge(NSRect r, NSString *text, BOOL muted, BOOL selected) {
    NSColor *blue = [NSColor colorWithCalibratedRed:0.52 green:0.59 blue:0.71 alpha:1];
    NSColor *fill = selected ? [NSColor whiteColor]
                  : (muted ? [NSColor colorWithCalibratedWhite:0.68 alpha:1] : blue);
    NSColor *textColor = selected ? (muted ? [NSColor colorWithCalibratedWhite:0.5 alpha:1] : blue) : [NSColor whiteColor];
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:r.size.height / 2 yRadius:r.size.height / 2];
    [fill setFill];
    [p fill];
    NSDictionary *a = MGAquaBadgeAttrs(textColor);
    NSSize s = [text sizeWithAttributes:a];
    [text drawAtPoint:NSMakePoint(floor(NSMidX(r) - s.width / 2), floor(NSMidY(r) - s.height / 2)) withAttributes:a];
}

NSImage *MGSystemIcon(NSString *name) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    id hit = [cache objectForKey:name];
    if (hit) return hit == [NSNull null] ? nil : hit;
    NSImage *img = nil;
    if ([name hasPrefix:@"/"]) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:name]) img = [[NSWorkspace sharedWorkspace] iconForFile:name];
    } else {
        NSString *path = [NSString stringWithFormat:@"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/%@.icns", name];
        img = [[NSImage alloc] initWithContentsOfFile:path];
    }
    [cache setObject:img ?: (id)[NSNull null] forKey:name];
    return img;
}
