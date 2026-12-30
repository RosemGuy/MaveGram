//
//  MGImageCache.h — декодирование картинок сразу в нужный размер (CGImageSource thumbnail),
//  одна фоновая очередь и NSCache с лимитом по байтам, зависящим от объёма ОЗУ.
//

#import <Cocoa/Cocoa.h>

@interface MGImageCache : NSObject
+ (MGImageCache *)shared;
// Есть ли декодер WebP (Contents/Frameworks/libwebpdecoder.dylib) — нужен для стикеров
+ (BOOL)canDecodeWebP;
- (NSImage *)cachedImageForPath:(NSString *)path pointSize:(CGFloat)points;
- (void)loadImageAtPath:(NSString *)path pointSize:(CGFloat)points completion:(void (^)(NSImage *image))completion;
- (void)removeAll;
@end
