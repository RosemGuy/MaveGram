//
//  MGModels.h — компактные модели. Из JSON TDLib берём только нужные поля,
//  остальное отбрасываем, чтобы не держать мегабайты словарей в памяти.
//

#import <Cocoa/Cocoa.h>

typedef enum {
    MGChatKindPrivate,
    MGChatKindGroup,
    MGChatKindChannel,
    MGChatKindSecret,
} MGChatKind;

@interface MGUser : NSObject
@property (nonatomic) long long userId;
@property (nonatomic, copy) NSString *firstName;
@property (nonatomic, copy) NSString *lastName;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *phone;
@property (nonatomic, copy) NSString *statusType;   // userStatusOnline / Offline / Recently...
@property (nonatomic) int wasOnline;
@property (nonatomic) int onlineExpires;
@property (nonatomic) BOOL isBot;
@property (nonatomic, copy) NSDictionary *photoSmall;   // file, аватар
@property (nonatomic, readonly) NSString *fullName;
- (void)updateFromJSON:(NSDictionary *)u;
- (void)updateStatusFromJSON:(NSDictionary *)status;
- (NSString *)statusText;
@end

@interface MGChat : NSObject
@property (nonatomic) long long chatId;
@property (nonatomic) MGChatKind kind;
@property (nonatomic) long long privateUserId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) long long order;              // позиция в основном списке, 0 = нет в списке
@property (nonatomic) BOOL pinned;
@property (nonatomic) int unreadCount;
@property (nonatomic) int mentionCount;
@property (nonatomic) BOOL markedUnread;
@property (nonatomic) BOOL useDefaultMute;
@property (nonatomic, copy) NSDictionary *notificationSettings;   // как прислал TDLib — для изменения
@property (nonatomic) long long supergroupId;                     // для супергрупп и каналов
@property (nonatomic) long long basicGroupId;                     // для обычных групп
@property (nonatomic, strong) NSMutableDictionary *listOrders;    // «f<id>»/«archive» -> order в папке/архиве
@property (nonatomic, copy) NSDictionary *permissions;            // chatPermissions
@property (nonatomic) int muteFor;
@property (nonatomic) long long lastReadOutboxId;
@property (nonatomic) long long lastReadInboxId;
@property (nonatomic, copy) NSDictionary *photoSmall;   // file
// Последнее сообщение — только то, что нужно в списке
@property (nonatomic, copy) NSString *lastText;
@property (nonatomic, copy) NSString *lastSender;
@property (nonatomic) int lastDate;
@property (nonatomic) BOOL lastOutgoing;
@property (nonatomic) long long lastMessageId;
@property (nonatomic, copy) NSString *draftText;
@end

typedef enum {
    MGMessageStyleBubble,
    MGMessageStyleService,
    MGMessageStyleBigEmoji,
} MGMessageStyle;

@interface MGMessage : NSObject
@property (nonatomic) long long messageId;
@property (nonatomic) long long chatId;
@property (nonatomic) long long senderId;
@property (nonatomic) BOOL senderIsChat;
@property (nonatomic) BOOL outgoing;
@property (nonatomic) BOOL pending;
@property (nonatomic) BOOL failed;
@property (nonatomic) int date;
@property (nonatomic) int editDate;
@property (nonatomic) MGMessageStyle style;
@property (nonatomic, strong) NSAttributedString *body;   // текст/подпись + подписи к вложениям
@property (nonatomic, copy) NSString *plainText;          // для копирования и уведомлений
@property (nonatomic, copy) NSString *forwardFrom;
@property (nonatomic, copy) NSString *replyPreview;        // текст сообщения, на которое ответили
@property (nonatomic) long long replyToMessageId;          // 0 — не ответ
@property (nonatomic) long long replyInChatId;            // чат исходного сообщения (бывает другой)
@property (nonatomic, copy) NSString *replyName;          // автор исходного; nil — ещё не загружено
@property (nonatomic) BOOL replyResolving;
@property (nonatomic) NSTimeInterval flashUntil;          // подсветка после перехода к сообщению
// Картинка (фото, превью видео)
@property (nonatomic, copy) NSDictionary *mediaFile;
@property (nonatomic) int mediaWidth;
@property (nonatomic) int mediaHeight;
@property (nonatomic) BOOL mediaIsVideo;
@property (nonatomic) BOOL mediaIsRound;       // видеосообщение — круглое
@property (nonatomic) BOOL mediaIsSticker;     // стикер — прозрачная картинка без «пузыря»
// Голосовое / музыка — встроенный плеер в сообщении
@property (nonatomic, copy) NSDictionary *audioFile;
@property (nonatomic) BOOL audioIsVoice;
@property (nonatomic) int audioDuration;
@property (nonatomic, copy) NSString *audioTitle;
@property (nonatomic, strong) NSArray *waveform;   // NSNumber 0…31
@property (nonatomic, copy) NSDictionary *fullMediaFile;   // самый большой размер фото — для просмотра
// Заполняет контроллер чата
@property (nonatomic) BOOL showsSender;        // имя над первым сообщением серии
@property (nonatomic) BOOL avatarColumn;       // входящее в группе — отступ под аватар
@property (nonatomic) BOOL showsAvatar;        // аватар у последнего сообщения серии
@property (nonatomic, copy) NSString *senderName;
// Файл, который можно скачать и открыть (документ, голос, видео, аудио)
@property (nonatomic, copy) NSDictionary *attachment;
@property (nonatomic, copy) NSString *attachmentName;

// Кэш раскладки (пересчитывается при смене ширины)
@property (nonatomic) CGFloat layoutWidth;
@property (nonatomic) CGFloat layoutHeight;

- (id)initWithJSON:(NSDictionary *)json;
- (void)applyContent:(NSDictionary *)content;
- (void)invalidateLayout;
@end

// Файл со статичной картинкой стикера (WebP/JPEG) или nil, если показать нечем
// (анимированный TGS/WebM без статичной миниатюры, либо нет декодера WebP)
NSDictionary *MGStickerImageFile(NSDictionary *sticker);

// Короткое описание содержимого — для списка чатов и уведомлений
NSString *MGContentSummary(NSDictionary *content);
NSString *MGSenderName(NSDictionary *senderId);
NSAttributedString *MGAttributedFormattedText(NSDictionary *formattedText, NSFont *font, NSColor *color);
