//
//  MGCells.h — ячейки списка чатов и ленты сообщений. Всё рисуется в drawRect,
//  без вложенных NSTextField и слоёв: так дешевле по памяти и быстрее на старых GPU.
//

#import <Cocoa/Cocoa.h>
#import "MGModels.h"

// Круглый аватар с тенью, бликом и кольцом
void MGDrawGlossyAvatar(NSRect r, NSImage *img, NSString *title, long long peerId);

#pragma mark - Список чатов

@interface MGChatCellView : NSTableCellView
@property (nonatomic, strong) MGChat *chat;
@end

// Строка списка с глянцевым выделением в цвет темы
@interface MGChatRowView : NSTableRowView
@end

#pragma mark - Лента

@class MGMessageCellView;

@protocol MGMessageCellOwner <NSObject, NSTextViewDelegate>
- (void)messageCell:(MGMessageCellView *)cell clickedMediaOf:(MGMessage *)message;
- (void)messageCell:(MGMessageCellView *)cell toggleAudioOf:(MGMessage *)message;
- (NSMenu *)menuForMessage:(MGMessage *)message;
- (BOOL)isMessageRead:(MGMessage *)message;
- (void)messageCell:(MGMessageCellView *)cell clickedReplyOf:(MGMessage *)message;   // переход к исходному
- (void)replyToMessage:(MGMessage *)message;                                           // двойной щелчок
@end

typedef struct {
    NSRect bubble;
    NSRect name;
    NSRect media;
    NSRect text;
    NSRect time;
    NSRect avatar;
    NSRect audio;      // встроенный плеер голосового/музыки
    NSRect reply;      // цитата сообщения, на которое ответили
    CGFloat height;
} MGMessageLayout;

@interface MGMessageTextView : NSTextView
@property (nonatomic, strong) MGMessage *message;
@end

@interface MGMessageCellView : NSView
@property (nonatomic, strong) MGMessage *message;
@property (nonatomic, unsafe_unretained) id<MGMessageCellOwner> owner;
+ (MGMessageLayout)layoutForMessage:(MGMessage *)m width:(CGFloat)width;
+ (CGFloat)heightForMessage:(MGMessage *)m width:(CGFloat)width;
- (void)refreshStatus;
- (void)refreshAudio;
@end

@interface MGDayCellView : NSView
@property (nonatomic, copy) NSString *text;
@end

// Таблица, которая пропускает клики в NSTextView внутри строк
@interface MGPassThroughTableView : NSTableView
@end

// Поле ввода с подсказкой (NSTextView placeholder в 10.8 нет)
@interface MGInputTextView : NSTextView
@property (nonatomic, copy) NSString *placeholder;
@end
