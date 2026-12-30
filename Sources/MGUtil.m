//
//  MGUtil.m
//

#import "MGUtil.h"
#include <sys/sysctl.h>

#pragma mark - JSON

static id MGValue(NSDictionary *d, NSString *key) {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    id v = [d objectForKey:key];
    return (v == [NSNull null]) ? nil : v;
}

NSString *MGStr(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

long long MGLong(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    // int64 TDLib отдаёт строкой, int53 — числом
    if ([v isKindOfClass:[NSString class]]) return [v longLongValue];
    if ([v isKindOfClass:[NSNumber class]]) return [v longLongValue];
    return 0;
}

int MGInt(NSDictionary *d, NSString *key) { return (int)MGLong(d, key); }

double MGDouble(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    if ([v respondsToSelector:@selector(doubleValue)]) return [v doubleValue];
    return 0;
}

BOOL MGBool(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    if ([v respondsToSelector:@selector(boolValue)]) return [v boolValue];
    return NO;
}

NSDictionary *MGDict(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    return [v isKindOfClass:[NSDictionary class]] ? v : nil;
}

NSArray *MGArray(NSDictionary *d, NSString *key) {
    id v = MGValue(d, key);
    return [v isKindOfClass:[NSArray class]] ? v : nil;
}

NSString *MGType(NSDictionary *d) { return MGStr(d, @"@type"); }

#pragma mark - Dates

static NSDateFormatter *MGFormatter(NSString *fmt) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary new];
    NSDateFormatter *f = [cache objectForKey:fmt];
    if (!f) {
        f = [NSDateFormatter new];
        f.locale = [[NSLocale alloc] initWithLocaleIdentifier:MGL(@"ru_RU")];
        f.dateFormat = fmt;
        [cache setObject:f forKey:fmt];
    }
    return f;
}

static NSCalendar *MGCalendar(void) {
    static NSCalendar *cal;
    if (!cal) cal = [NSCalendar currentCalendar];
    return cal;
}

BOOL MGSameDay(int a, int b) {
    NSCalendar *cal = MGCalendar();
    unsigned flags = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit;
    NSDateComponents *ca = [cal components:flags fromDate:[NSDate dateWithTimeIntervalSince1970:a]];
    NSDateComponents *cb = [cal components:flags fromDate:[NSDate dateWithTimeIntervalSince1970:b]];
    return ca.year == cb.year && ca.month == cb.month && ca.day == cb.day;
}

NSString *MGFormatTime(int t) {
    if (t <= 0) return @"";
    return [MGFormatter(@"HH:mm") stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}

NSString *MGFormatListDate(int t) {
    if (t <= 0) return @"";
    int now = (int)[[NSDate date] timeIntervalSince1970];
    NSDate *d = [NSDate dateWithTimeIntervalSince1970:t];
    if (MGSameDay(t, now)) return [MGFormatter(@"HH:mm") stringFromDate:d];
    if (now - t < 6 * 86400) return [MGFormatter(@"EE") stringFromDate:d];
    return [MGFormatter(MGL(@"dd.MM.yy")) stringFromDate:d];
}

NSString *MGFormatDay(int t) {
    int now = (int)[[NSDate date] timeIntervalSince1970];
    if (MGSameDay(t, now)) return MGL(@"Сегодня");
    if (MGSameDay(t, now - 86400)) return MGL(@"Вчера");
    NSDate *d = [NSDate dateWithTimeIntervalSince1970:t];
    NSDateComponents *cy = [MGCalendar() components:NSYearCalendarUnit fromDate:d];
    NSDateComponents *ny = [MGCalendar() components:NSYearCalendarUnit fromDate:[NSDate date]];
    return [MGFormatter(cy.year == ny.year ? MGL(@"d MMMM") : MGL(@"d MMMM yyyy")) stringFromDate:d];
}

NSString *MGFormatDuration(int s) {
    if (s < 0) s = 0;
    if (s >= 3600) return [NSString stringWithFormat:@"%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60];
    return [NSString stringWithFormat:@"%d:%02d", s / 60, s % 60];
}

NSString *MGFormatBytes(long long b) {
    if (b <= 0) return @"";
    if (b < 1024) return [NSString stringWithFormat:MGL(@"%lld Б"), b];
    if (b < 1024 * 1024) return [NSString stringWithFormat:MGL(@"%.0f КБ"), b / 1024.0];
    if (b < 1024LL * 1024 * 1024) return [NSString stringWithFormat:MGL(@"%.1f МБ"), b / 1048576.0];
    return [NSString stringWithFormat:MGL(@"%.2f ГБ"), b / 1073741824.0];
}

#pragma mark - Look

NSColor *MGPeerColor(long long peerId) {
    static const CGFloat c[][3] = {
        {0.89, 0.36, 0.33}, {0.95, 0.60, 0.25}, {0.55, 0.43, 0.85}, {0.35, 0.69, 0.33},
        {0.25, 0.66, 0.77}, {0.31, 0.54, 0.85}, {0.86, 0.40, 0.60},
    };
    long long idx = peerId < 0 ? -peerId : peerId;
    const CGFloat *p = c[idx % 7];
    return [NSColor colorWithCalibratedRed:p[0] green:p[1] blue:p[2] alpha:1];
}

NSString *MGInitials(NSString *title) {
    NSMutableString *r = [NSMutableString string];
    NSArray *parts = [title componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    for (NSString *p in parts) {
        if (!p.length) continue;
        NSRange first = [p rangeOfComposedCharacterSequenceAtIndex:0];
        NSString *ch = [p substringWithRange:first];
        // Пропускаем эмодзи и знаки — только буквы/цифры
        unichar u = [ch characterAtIndex:0];
        if (![[NSCharacterSet alphanumericCharacterSet] characterIsMember:u]) continue;
        [r appendString:[ch uppercaseString]];
        if (r.length >= 2) break;
    }
    return r.length ? r : @"?";
}

void MGDrawAvatar(NSRect rect, NSImage *photo, NSString *title, long long peerId) {
    [NSGraphicsContext saveGraphicsState];
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:rect];
    [circle addClip];
    if (photo) {
        [photo drawInRect:rect fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0
           respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
    } else {
        NSColor *base = MGPeerColor(peerId);
        NSGradient *g = [[NSGradient alloc] initWithStartingColor:[base highlightWithLevel:0.25] endingColor:base];
        [g drawInRect:rect angle:90];
        NSString *ini = MGInitials(title ?: @"");
        NSDictionary *attrs = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:floor(rect.size.height * 0.38)],
                                NSForegroundColorAttributeName: [NSColor whiteColor]};
        NSSize s = [ini sizeWithAttributes:attrs];
        [ini drawAtPoint:NSMakePoint(NSMidX(rect) - s.width / 2, NSMidY(rect) - s.height / 2) withAttributes:attrs];
    }
    [NSGraphicsContext restoreGraphicsState];
}

NSImage *MGAvatarImage(NSImage *photo, NSString *title, long long peerId, CGFloat side) {
    // imageWithSize:flipped:drawingHandler: (10.8+) — рисуется под текущее разрешение (Retina)
    return [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect r) {
        MGDrawAvatar(r, photo, title, peerId);
        return YES;
    }];
}

#pragma mark - Machine

unsigned long long MGPhysicalMemory(void) {
    return [[NSProcessInfo processInfo] physicalMemory];
}

BOOL MGIsLowMemoryMac(void) {
    return MGPhysicalMemory() <= (2ULL * 1024 * 1024 * 1024 + 64ULL * 1024 * 1024);
}

NSUInteger MGImageCacheBudget(void) {
    unsigned long long mem = MGPhysicalMemory();
    if (mem <= 1100ULL * 1024 * 1024) return 12 * 1024 * 1024;   // 1 ГБ: 12 МБ картинок
    if (mem <= 2200ULL * 1024 * 1024) return 24 * 1024 * 1024;   // 2 ГБ: 24 МБ
    return 64 * 1024 * 1024;
}

NSString *MGHardwareModel(void) {
    char buf[128] = {0};
    size_t len = sizeof(buf) - 1;
    if (sysctlbyname("hw.model", buf, &len, NULL, 0) == 0 && buf[0]) return [NSString stringWithUTF8String:buf];
    return @"Mac";
}

#pragma mark - Paths

static NSString *MGEnsureDir(NSString *p) {
    [[NSFileManager defaultManager] createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL];
    return p;
}

NSString *MGAppSupportDir(void) {
    NSString *base = MGFirst(NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES));
    // Каталог оставлен прежним (до переименования в MaveGram), чтобы не потерять вход и кэш
    return MGEnsureDir([base stringByAppendingPathComponent:@"MavGram"]);
}

NSString *MGCachesDir(void) {
    NSString *base = MGFirst(NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES));
    // Каталог оставлен прежним (до переименования в MaveGram), чтобы не потерять вход и кэш
    return MGEnsureDir([base stringByAppendingPathComponent:@"MavGram"]);
}
