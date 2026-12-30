//
//  MGMainWindowController.h — главное окно: тулбар с поиском, список чатов, панель чата.
//

#import <Cocoa/Cocoa.h>

@interface MGMainWindowController : NSWindowController
- (void)selectChat:(long long)chatId;
- (void)focusSearch;
@end
