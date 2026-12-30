//
//  MGVideoNote.h — запись видеосообщений («кружков»): камера → квадратный MP4 384×384 (H.264 + AAC).
//

#import <Cocoa/Cocoa.h>
#import <CoreMedia/CoreMedia.h>

extern const int MGVideoNoteSide;          // сторона кадра, px
extern const NSTimeInterval MGVideoNoteMaxDuration;

// Кодировщик: принимает кадры и звук с камеры (любого размера), обрезает по центру до квадрата
@interface MGVideoNoteWriter : NSObject
- (id)initWithPath:(NSString *)path audio:(BOOL)audio;
- (void)appendVideo:(CMSampleBufferRef)sb;
- (void)appendAudio:(CMSampleBufferRef)sb;
- (void)finish:(void (^)(BOOL ok))done;   // done вызывается на произвольном потоке
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) NSString *path;
@end

// Лист записи поверх окна чата
@interface MGVideoNoteRecorder : NSWindowController
// done: путь к mp4, длительность в секундах, сторона кадра и путь к JPEG-обложке (может быть nil)
+ (void)beginSheetForWindow:(NSWindow *)parent
                 completion:(void (^)(NSString *path, int duration, int length, NSString *thumbPath))done;
@end
