//
//  MGChatViewController.h — правая панель: шапка, лента сообщений, поле ввода.
//

#import <Cocoa/Cocoa.h>
#import "MGCells.h"

// Просьба главному окну открыть чат (по клику на упоминание): userInfo @{@"chat_id"}
extern NSString *const MGOpenChatRequestNotification;

@interface MGChatViewController : NSObject <NSTableViewDataSource, NSTableViewDelegate, MGMessageCellOwner>
@property (nonatomic, readonly) NSView *view;
@property (nonatomic, readonly) long long chatId;
- (void)openChat:(long long)chatId;
- (void)windowBecameKey;
- (void)focusInput;
@end
