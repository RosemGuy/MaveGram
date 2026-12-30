//
//  MGTDClient.m
//

#import "MGTDClient.h"
#import "MGUtil.h"
#include <dlfcn.h>

typedef int (*td_create_client_id_fn)(void);
typedef void (*td_send_fn)(int, const char *);
typedef const char *(*td_receive_fn)(double);
typedef const char *(*td_execute_fn)(const char *);

static td_create_client_id_fn p_create;
static td_send_fn p_send;
static td_receive_fn p_receive;
static td_execute_fn p_execute;

@implementation MGTDClient {
    int _clientId;
    NSMutableDictionary *_handlers;   // только с главного потока
    unsigned long long _nextExtra;
    NSThread *_thread;
    volatile BOOL _running;
}

+ (MGTDClient *)shared {
    static MGTDClient *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [MGTDClient new]; });
    return c;
}

- (id)init {
    if ((self = [super init])) {
        _handlers = [NSMutableDictionary new];
        _nextExtra = 1;
    }
    return self;
}

#pragma mark - Library

- (BOOL)loadLibrary:(NSString **)errorText {
    if (p_send) return YES;
    NSMutableArray *candidates = [NSMutableArray array];
    NSString *env = [[[NSProcessInfo processInfo] environment] objectForKey:@"MG_TDJSON_PATH"];
    if (env.length) [candidates addObject:env];
    NSString *fw = [[NSBundle mainBundle] privateFrameworksPath];
    if (fw) [candidates addObject:[fw stringByAppendingPathComponent:@"libtdjson.dylib"]];
    [candidates addObject:@"/opt/local/lib/libtdjson.dylib"];
    [candidates addObject:@"/usr/local/lib/libtdjson.dylib"];

    NSMutableString *log = [NSMutableString string];
    void *h = NULL;
    for (NSString *path in candidates) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
        h = dlopen([path fileSystemRepresentation], RTLD_NOW | RTLD_LOCAL);
        if (h) break;
        const char *e = dlerror();
        [log appendFormat:@"%@: %s\n", path, e ? e : "?"];
    }
    if (!h) {
        if (errorText) *errorText = log.length ? log : MGL(@"libtdjson.dylib не найдена в Contents/Frameworks.");
        return NO;
    }
    p_create = (td_create_client_id_fn)dlsym(h, "td_create_client_id");
    p_send = (td_send_fn)dlsym(h, "td_send");
    p_receive = (td_receive_fn)dlsym(h, "td_receive");
    p_execute = (td_execute_fn)dlsym(h, "td_execute");
    if (!p_create || !p_send || !p_receive || !p_execute) {
        p_send = NULL;
        if (errorText) *errorText = MGL(@"В libtdjson.dylib нет нужных функций (нужен TDLib 1.7+).");
        return NO;
    }
    return YES;
}

#pragma mark - Lifecycle

- (void)startNewClient {
    // Ожидающие ответа обработчики старого клиента больше не придут
    [_handlers removeAllObjects];
    _clientId = p_create();
    if (!_running) {
        _running = YES;
        _thread = [[NSThread alloc] initWithTarget:self selector:@selector(receiveLoop) object:nil];
        _thread.name = @"tdlib-receive";
        [_thread start];
    }
    // TDLib начинает работу после первого запроса
    [self send:@{@"@type": @"getOption", @"name": @"version"}];
}

- (void)stop {
    _running = NO;
}

#pragma mark - Send

- (NSString *)jsonString:(NSDictionary *)obj {
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
}

- (void)send:(NSDictionary *)query {
    [self send:query handler:nil];
}

- (void)send:(NSDictionary *)query handler:(MGTDHandler)handler {
    if (!p_send || !query) return;
    NSMutableDictionary *q = [query mutableCopy];
    if (handler) {
        NSString *extra = [NSString stringWithFormat:@"%llu", _nextExtra++];
        [q setObject:extra forKey:@"@extra"];
        [_handlers setObject:[handler copy] forKey:extra];
    }
    NSString *json = [self jsonString:q];
    if (json) p_send(_clientId, [json UTF8String]);
}

- (NSDictionary *)execute:(NSDictionary *)query {
    if (!p_execute) return nil;
    NSString *json = [self jsonString:query];
    const char *r = p_execute([json UTF8String]);
    if (!r) return nil;
    NSData *data = [NSData dataWithBytes:r length:strlen(r)];
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
}

#pragma mark - Receive

- (void)receiveLoop {
    while (_running) {
        @autoreleasepool {
            NSMutableArray *batch = nil;
            const char *r = p_receive(2.0);
            // Пачками: при старте TDLib шлёт сотни обновлений, один dispatch на пачку
            // намного дешевле, чем один на каждое обновление (важно для Core 2 Duo).
            while (r) {
                // Строка живёт только до следующего td_receive — копируем сразу
                NSData *data = [[NSData alloc] initWithBytes:r length:strlen(r)];
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([obj isKindOfClass:[NSDictionary class]]) {
                    if (!batch) batch = [NSMutableArray arrayWithCapacity:64];
                    [batch addObject:obj];
                }
                if (batch.count >= 200) break;
                r = p_receive(0);
            }
            if (batch) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self dispatchBatch:batch]; });
            }
        }
    }
}

- (void)dispatchBatch:(NSArray *)batch {
    for (NSDictionary *obj in batch) {
        @autoreleasepool {
            id cid = [obj objectForKey:@"@client_id"];
            if (cid && [cid intValue] != _clientId) continue;   // ответ от старого клиента
            NSString *extra = [obj objectForKey:@"@extra"];
            if ([extra isKindOfClass:[NSString class]]) {
                MGTDHandler h = [_handlers objectForKey:extra];
                if (h) {
                    [_handlers removeObjectForKey:extra];
                    h(obj);
                }
                continue;
            }
            if (self.updateHandler) self.updateHandler(obj);
        }
    }
}

@end
