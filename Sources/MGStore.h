//
//  MGStore.h — состояние клиента: авторизация, чаты, пользователи, файлы.
//  Живёт на главном потоке, рассылает NSNotification.
//

#import <Cocoa/Cocoa.h>
#import "MGModels.h"

extern NSString *const MGAuthStateChangedNotification;     // userInfo: @"state" -> NSDictionary
extern NSString *const MGConnectionChangedNotification;
extern NSString *const MGChatListChangedNotification;      // склеивается, не чаще ~4 раз в секунду
extern NSString *const MGChatChangedNotification;          // object: MGChat (шапка/прочитанность)
extern NSString *const MGUserChangedNotification;          // object: MGUser
extern NSString *const MGChatFoldersChangedNotification;   // список папок изменился
extern NSString *const MGDefaultsNotify;          // показывать уведомления
extern NSString *const MGDefaultsNotifySound;     // со звуком
extern NSString *const MGDefaultsNotifyPreview;   // показывать текст сообщения
extern NSString *const MGNewMessageNotification;           // userInfo: @"message" -> NSDictionary
extern NSString *const MGMessageSentNotification;          // userInfo: @"message", @"old_id"
extern NSString *const MGMessagesDeletedNotification;      // userInfo: @"chat_id", @"ids"
extern NSString *const MGMessageContentNotification;       // userInfo: @"chat_id", @"message_id", @"content"
extern NSString *const MGChatActionNotification;           // object: NSNumber chat id

extern NSString *const MGDefaultsApiId;
extern NSString *const MGDefaultsApiHash;
extern NSString *const MGDefaultsProxyType;     // 0 нет, 1 SOCKS5, 2 MTProto, 3 HTTP
extern NSString *const MGDefaultsProxyServer;
extern NSString *const MGDefaultsProxyPort;
extern NSString *const MGDefaultsProxyUser;
extern NSString *const MGDefaultsProxyPass;     // пароль или secret для MTProto

typedef void (^MGFileCompletion)(NSString *path);

@interface MGStore : NSObject

+ (MGStore *)shared;

@property (nonatomic, readonly) NSDictionary *authState;
@property (nonatomic, readonly) NSString *authStateType;
@property (nonatomic, readonly) NSString *connectionState;   // nil, если всё в порядке
@property (nonatomic, readonly) long long myUserId;
@property (nonatomic) long long openChatId;                  // открытый сейчас чат
@property (nonatomic, readonly) BOOL allChatsLoaded;

- (void)start;
- (BOOL)hasApiCredentials;
- (void)sendTdlibParameters;
- (void)applyProxySettings;
- (void)logOut;
- (void)resetApiCredentialsAndRestart;   // при API_ID_INVALID
- (void)closeWithCompletion:(void (^)(void))done;

- (MGChat *)chatWithId:(long long)chatId;
- (MGUser *)userWithId:(long long)userId;
- (NSArray *)sortedChats;
- (void)loadMoreChats;
- (BOOL)isChatMuted:(MGChat *)chat;
// Можно ли писать в чат (в каналах — только админам с правом публикации)
- (BOOL)canPostInChat:(MGChat *)chat;
// Не вступил в канал/группу (показываем «Подписаться»)
- (BOOL)hasLeftChat:(MGChat *)chat;
- (void)setChat:(MGChat *)chat muted:(BOOL)muted;
// Объекты supergroup / basicGroup из TDLib (для профиля)
- (NSDictionary *)supergroupForChat:(MGChat *)chat;
// Папки Telegram: @{@"id", @"title"}; пустой массив — папок нет
@property (nonatomic, readonly) NSArray *chatFolders;
// Чаты папки или архива по порядку; key — @"f<id>" или @"archive"
- (NSArray *)sortedChatsInList:(NSString *)key;
- (void)loadChatsInList:(NSString *)key;
- (NSDictionary *)basicGroupForChat:(MGChat *)chat;
// Текущее время по часам сервера (часы старых Mac часто сбиты)
- (int)serverNow;
// Путь к уже скачанному аватару отправителя/чата или nil
- (NSDictionary *)photoForSender:(long long)senderId isChat:(BOOL)isChat;
- (int)totalUnread;
- (NSString *)actionTextForChat:(long long)chatId;
- (NSString *)subtitleForChat:(MGChat *)chat;

// Файлы: колбэк вызывается, когда файл есть на диске (сразу, если уже скачан)
- (void)fetchFile:(NSDictionary *)file priority:(int)priority completion:(MGFileCompletion)completion;
- (NSString *)localPathForFile:(NSDictionary *)file;

@end
