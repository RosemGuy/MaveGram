//
//  MGImageCache.m
//

#import "MGImageCache.h"
#import "MGUtil.h"
#import <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>

// --- WebP: libwebpdecoder.dylib подгружается при первой необходимости ---
typedef int (*MGWebPGetInfoFn)(const uint8_t *, size_t, int *, int *);
typedef uint8_t *(*MGWebPDecodeRGBAFn)(const uint8_t *, size_t, int *, int *);
typedef void (*MGWebPFreeFn)(void *);
static MGWebPGetInfoFn gWebPGetInfo;
static MGWebPDecodeRGBAFn gWebPDecodeRGBA;
static MGWebPFreeFn gWebPFree;

static BOOL MGLoadWebP(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *paths = [NSMutableArray array];
        NSString *fw = [[NSBundle mainBundle] privateFrameworksPath];
        if (fw) [paths addObject:[fw stringByAppendingPathComponent:@"libwebpdecoder.dylib"]];
        [paths addObject:@"/opt/local/lib/libwebpdecoder.dylib"];
        [paths addObject:@"/usr/local/lib/libwebpdecoder.dylib"];
        for (NSString *p in paths) {
            void *h = dlopen([p fileSystemRepresentation], RTLD_NOW | RTLD_LOCAL);
            if (!h) continue;
            gWebPGetInfo = (MGWebPGetInfoFn)dlsym(h, "WebPGetInfo");
            gWebPDecodeRGBA = (MGWebPDecodeRGBAFn)dlsym(h, "WebPDecodeRGBA");
            gWebPFree = (MGWebPFreeFn)dlsym(h, "WebPFree");
            if (gWebPGetInfo && gWebPDecodeRGBA) break;
            gWebPGetInfo = NULL; gWebPDecodeRGBA = NULL; gWebPFree = NULL;
        }
    });
    return gWebPDecodeRGBA != NULL;
}

static BOOL MGIsWebP(NSData *d) {
    if (d.length < 12) return NO;
    const char *b = d.bytes;
    return memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0;
}

// Декодирует WebP и сразу уменьшает до maxPx (премультиплицированный RGBA)
static CGImageRef MGCreateWebPImage(NSData *d, int maxPx) {
    if (!MGLoadWebP()) return NULL;
    int w = 0, h = 0;
    if (!gWebPGetInfo(d.bytes, d.length, &w, &h) || w <= 0 || h <= 0 || w > 4096 || h > 4096) return NULL;
    uint8_t *rgba = gWebPDecodeRGBA(d.bytes, d.length, &w, &h);
    if (!rgba) return NULL;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef prov = CGDataProviderCreateWithData(NULL, rgba, (size_t)w * h * 4, NULL);
    CGImageRef full = CGImageCreate(w, h, 8, 32, (size_t)w * 4, cs,
                                    (CGBitmapInfo)(kCGBitmapByteOrderDefault | kCGImageAlphaLast), prov, NULL, YES, kCGRenderingIntentDefault);
    CGImageRef out = NULL;
    if (full) {
        CGFloat s = MIN(1.0, (CGFloat)maxPx / MAX(w, h));
        size_t tw = MAX(1, (size_t)lround(w * s)), th = MAX(1, (size_t)lround(h * s));
        CGContextRef ctx = CGBitmapContextCreate(NULL, tw, th, 8, tw * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (ctx) {
            CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
            CGContextDrawImage(ctx, CGRectMake(0, 0, tw, th), full);
            out = CGBitmapContextCreateImage(ctx);
            CGContextRelease(ctx);
        }
        CGImageRelease(full);
    }
    CGDataProviderRelease(prov);
    CGColorSpaceRelease(cs);
    if (gWebPFree) gWebPFree(rgba); else free(rgba);
    return out;
}

@implementation MGImageCache {
    NSCache *_cache;
    dispatch_queue_t _queue;
    NSMutableDictionary *_inFlight;   // key -> NSMutableArray<block>
}

+ (BOOL)canDecodeWebP { return MGLoadWebP(); }

+ (MGImageCache *)shared {
    static MGImageCache *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [MGImageCache new]; });
    return c;
}

- (id)init {
    if ((self = [super init])) {
        _cache = [NSCache new];
        _cache.totalCostLimit = MGImageCacheBudget();
        _cache.countLimit = MGIsLowMemoryMac() ? 150 : 400;
        // Одна последовательная очередь: на двухъядерном Core 2 Duo параллельное
        // декодирование только мешает интерфейсу и раздувает пиковую память.
        _queue = dispatch_queue_create("mavgram.images", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
        _inFlight = [NSMutableDictionary new];
    }
    return self;
}

- (NSString *)keyForPath:(NSString *)path pixels:(int)px {
    return [NSString stringWithFormat:@"%d|%@", px, path];
}

- (int)pixelsFor:(CGFloat)points {
    CGFloat scale = [[NSScreen mainScreen] backingScaleFactor];
    return (int)ceil(points * (scale > 0 ? scale : 1));
}

- (NSImage *)cachedImageForPath:(NSString *)path pointSize:(CGFloat)points {
    if (!path) return nil;
    return [_cache objectForKey:[self keyForPath:path pixels:[self pixelsFor:points]]];
}

- (void)loadImageAtPath:(NSString *)path pointSize:(CGFloat)points completion:(void (^)(NSImage *))completion {
    if (!path) { if (completion) completion(nil); return; }
    int px = [self pixelsFor:points];
    NSString *key = [self keyForPath:path pixels:px];
    NSImage *hit = [_cache objectForKey:key];
    if (hit) { if (completion) completion(hit); return; }

    NSMutableArray *waiters = [_inFlight objectForKey:key];
    if (waiters) { if (completion) [waiters addObject:[completion copy]]; return; }
    waiters = [NSMutableArray array];
    if (completion) [waiters addObject:[completion copy]];
    [_inFlight setObject:waiters forKey:key];

    CGFloat scale = (CGFloat)px / points;
    dispatch_async(_queue, ^{
        NSImage *img = nil;
        NSUInteger cost = 0;
        @autoreleasepool {
            NSURL *url = [NSURL fileURLWithPath:path];
            CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
            if (src) {
                NSDictionary *opts = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                       (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                                       (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @(px)};
                CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
                if (cg) {
                    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
                    img = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(w / scale, h / scale)];
                    cost = w * h * 4;
                    CGImageRelease(cg);
                }
                CFRelease(src);
            }
            if (!img) {
                NSData *d = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
                if (MGIsWebP(d)) {
                    CGImageRef cg = MGCreateWebPImage(d, px);
                    if (cg) {
                        size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
                        img = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(w / scale, h / scale)];
                        cost = w * h * 4;
                        CGImageRelease(cg);
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (img) [self->_cache setObject:img forKey:key cost:cost];
            NSArray *ws = [self->_inFlight objectForKey:key];
            [self->_inFlight removeObjectForKey:key];
            for (void (^c)(NSImage *) in ws) c(img);
        });
    });
}

- (void)removeAll {
    [_cache removeAllObjects];
}

@end
