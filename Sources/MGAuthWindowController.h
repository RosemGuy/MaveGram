//
//  MGAuthWindowController.h — окно входа: api_id → номер → код → пароль/регистрация.
//

#import <Cocoa/Cocoa.h>

@interface MGAuthWindowController : NSWindowController
- (void)updateForAuthState:(NSDictionary *)state error:(NSString *)error;
@end
