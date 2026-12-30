//
//  MGComposerViews.h — элементы над полем ввода: панель ответа, подсказки упоминаний,
//  круглая кнопка перехода к упоминаниям.
//

#import <Cocoa/Cocoa.h>

// «Ответ Имени: текст…» с крестиком — над полем ввода
@interface MGReplyPanel : NSView
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, weak) id target;
@property (nonatomic) SEL closeAction;
@end

// Список участников при наборе «@…»: строки — словари @{@"user_id", @"name", @"username"}
@interface MGMentionList : NSView
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) NSInteger selected;
@property (nonatomic, weak) id target;
@property (nonatomic) SEL pickAction;   // - (void)pick:(NSDictionary *)item
+ (CGFloat)heightForCount:(NSUInteger)n;
- (void)moveBy:(NSInteger)d;
- (NSDictionary *)selectedItem;
@end

// Круглая кнопка «@» со счётчиком непрочитанных упоминаний
@interface MGJumpButton : NSControl
@property (nonatomic, copy) NSString *glyph;
@property (nonatomic) int count;
@end
