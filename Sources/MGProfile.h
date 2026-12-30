//
//  MGProfile.h — «Сведения» о пользователе, группе или канале (NSPopover под шапкой чата).
//

#import <Cocoa/Cocoa.h>

@class MGChat;

@interface MGProfile : NSViewController
+ (void)showForChat:(MGChat *)chat relativeToView:(NSView *)view;
@end
