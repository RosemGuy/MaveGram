//
//  MGMedia.h — воспроизведение внутри приложения:
//  голосовые (Ogg Opus через libopus.dylib) и музыка — в сообщении,
//  видео/GIF/видеосообщения — в отдельном окне (AVKit на 10.9, QTKit на 10.8).
//

#import <Cocoa/Cocoa.h>

@class MGMessage;

extern NSString *const MGAudioPlayerChangedNotification;   // userInfo: @"message_id"

@interface MGAudioPlayer : NSObject
+ (MGAudioPlayer *)shared;
+ (BOOL)canDecodeOpus;
- (void)toggleMessage:(MGMessage *)m;
- (BOOL)isPlaying:(MGMessage *)m;
- (BOOL)isLoading:(MGMessage *)m;
// 0…1 для текущего сообщения, иначе -1
- (double)progressFor:(MGMessage *)m;
- (double)currentTimeFor:(MGMessage *)m;
- (void)seek:(MGMessage *)m toFraction:(double)f;
- (void)stop;
@end

@interface MGVideoWindow : NSWindowController
+ (MGVideoWindow *)shared;
- (void)playFileAtPath:(NSString *)path title:(NSString *)title size:(NSSize)size;
@end

// Распаковка волны голосового (5-битные значения из TDLib) в массив NSNumber 0…31
NSArray *MGDecodeWaveform(NSString *base64);
