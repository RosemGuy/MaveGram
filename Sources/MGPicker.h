//
//  MGPicker.h — всплывающая панель (NSPopover) с эмодзи и стикерами.
//

#import <Cocoa/Cocoa.h>

@interface MGPickerViewController : NSViewController
@property (nonatomic, copy) void (^onEmoji)(NSString *emoji);
@property (nonatomic, copy) void (^onSticker)(NSDictionary *sticker);   // объект sticker из TDLib
@end
