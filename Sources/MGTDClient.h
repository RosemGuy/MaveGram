//
//  MGTDClient.h — тонкая обёртка над JSON-интерфейсом TDLib (libtdjson.dylib).
//  Библиотека грузится через dlopen, так что приложение собирается и без неё.
//  Все обработчики вызываются на главном потоке.
//

#import <Foundation/Foundation.h>

typedef void (^MGTDHandler)(NSDictionary *result);

@interface MGTDClient : NSObject

+ (MGTDClient *)shared;

- (BOOL)loadLibrary:(NSString **)errorText;
- (void)startNewClient;              // создаёт (или пересоздаёт после logOut) клиента
- (void)stop;                        // останавливает поток приёма

- (void)send:(NSDictionary *)query;
- (void)send:(NSDictionary *)query handler:(MGTDHandler)handler;
- (NSDictionary *)execute:(NSDictionary *)query;   // синхронные методы TDLib

// Получает все обновления (объекты без @extra), на главном потоке
@property (nonatomic, copy) void (^updateHandler)(NSDictionary *update);

@end

static inline BOOL MGIsError(NSDictionary *r) {
    return r == nil || [[r objectForKey:@"@type"] isEqual:@"error"];
}
