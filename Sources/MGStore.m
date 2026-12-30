//
//  MGStore.m
//

#import "MGStore.h"
#import "MGTDClient.h"
#import "MGUtil.h"

NSString *const MGAuthStateChangedNotification = @"MGAuthStateChanged";
NSString *const MGConnectionChangedNotification = @"MGConnectionChanged";
NSString *const MGChatListChangedNotification = @"MGChatListChanged";
NSString *const MGChatChangedNotification = @"MGChatChanged";
NSString *const MGUserChangedNotification = @"MGUserChanged";
NSString *const MGNewMessageNotification = @"MGNewMessage";
NSString *const MGChatFoldersChangedNotification = @"MGChatFoldersChanged";
NSString *const MGDefaultsNotify = @"Notify";
NSString *const MGDefaultsNotifySound = @"NotifySound";
NSString *const MGDefaultsNotifyPreview = @"NotifyPreview";
static int gServerTimeOffset;
NSString *const MGMessageSentNotification = @"MGMessageSent";
NSString *const MGMessagesDeletedNotification = @"MGMessagesDeleted";
NSString *const MGMessageContentNotification = @"MGMessageContent";
NSString *const MGChatActionNotification = @"MGChatAction";

NSString *const MGDefaultsApiId = @"ApiId";
NSString *const MGDefaultsApiHash = @"ApiHash";
NSString *const MGDefaultsProxyType = @"ProxyType";
NSString *const MGDefaultsProxyServer = @"ProxyServer";
NSString *const MGDefaultsProxyPort = @"ProxyPort";
NSString *const MGDefaultsProxyUser = @"ProxyUser";
NSString *const MGDefaultsProxyPass = @"ProxyPass";

#define NC [NSNotificationCenter defaultCenter]

// Ключи API, вшитые в сборку (Sources/MGApiKeys.h, не публикуется). Без него — спросит при первом запуске.
#if defined(__has_include)
#if __has_include("MGApiKeys.h")
#import "MGApiKeys.h"
#endif
#endif

static NSInteger MGApiId(void) {
#ifdef MG_EMBEDDED_API_ID
    if (MG_EMBEDDED_API_ID > 0) return MG_EMBEDDED_API_ID;
#endif
    return [[NSUserDefaults standardUserDefaults] integerForKey:MGDefaultsApiId];
}

static NSString *MGApiHash(void) {
#ifdef MG_EMBEDDED_API_HASH
    if (strlen(MG_EMBEDDED_API_HASH) > 0) return @MG_EMBEDDED_API_HASH;
#endif
    return [[NSUserDefaults standardUserDefaults] stringForKey:MGDefaultsApiHash] ?: @"";
}

@implementation MGStore {
    NSMutableDictionary *_supergroupStatus;   // supergroup id -> chatMemberStatus*
    NSMutableDictionary *_supergroups;        // supergroup id -> supergroup
    NSMutableDictionary *_basicGroups;        // basic group id -> basicGroup
    NSArray *_chatFolders;
    NSMutableSet *_listsLoading, *_listsComplete;
    NSMutableDictionary *_chats;        // NSNumber -> MGChat
    NSMutableDictionary *_users;        // NSNumber -> MGUser
    NSMutableDictionary *_filePaths;    // NSNumber(file id) -> путь скачанного файла
    NSMutableDictionary *_fileWaiters;  // NSNumber(file id) -> NSMutableArray<MGFileCompletion>
    NSMutableSet *_failedFiles;         // file id, которые не удалось скачать
    NSMutableDictionary *_scopeMute;    // @"private"/@"group"/@"channel" -> NSNumber
    NSMutableDictionary *_actions;      // NSNumber chat id -> @{text, until}
    NSArray *_sortedCache;
    BOOL _listChangeScheduled;
    BOOL _loadingChats;
    void (^_closeCompletion)(void);
}

+ (MGStore *)shared {
    static MGStore *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [MGStore new]; });
    return s;
}

- (id)init {
    if ((self = [super init])) {
        _chats = [NSMutableDictionary new];
        _users = [NSMutableDictionary new];
        _filePaths = [NSMutableDictionary new];
        _fileWaiters = [NSMutableDictionary new];
        _failedFiles = [NSMutableSet new];
        _scopeMute = [NSMutableDictionary new];
        _actions = [NSMutableDictionary new];
    }
    return self;
}

- (void)start {
    MGTDClient *client = [MGTDClient shared];
    // Меньше логов — меньше дисковых операций на старых HDD
    NSString *verb = [[[NSProcessInfo processInfo] environment] objectForKey:@"MG_TD_VERBOSITY"];
    [client execute:@{@"@type": @"setLogVerbosityLevel", @"new_verbosity_level": @(verb ? [verb intValue] : 1)}];
    __unsafe_unretained MGStore *weakSelf = self;   // синглтон, живёт всегда
    client.updateHandler = ^(NSDictionary *u) { [weakSelf handleUpdate:u]; };
    [client startNewClient];
}

- (void)resetState {
    [_chats removeAllObjects];
    [_users removeAllObjects];
    [_filePaths removeAllObjects];
    [_fileWaiters removeAllObjects];
    [_failedFiles removeAllObjects];
    [_actions removeAllObjects];
    _sortedCache = nil;
    _allChatsLoaded = NO;
    _loadingChats = NO;
    _myUserId = 0;
    [self markListDirty];
}

#pragma mark - Parameters

- (BOOL)hasApiCredentials {
    return MGApiId() > 0 && MGApiHash().length > 0;
}

- (void)sendTdlibParameters {
    NSString *lang = MGFirst([NSLocale preferredLanguages]) ?: @"ru";
    NSString *appVersion = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"0.1";
    NSString *osVersion = [[NSProcessInfo processInfo] operatingSystemVersionString] ?: @"OS X";
    NSDictionary *q = @{
        @"@type": @"setTdlibParameters",
        @"use_test_dc": @NO,
        @"database_directory": [MGAppSupportDir() stringByAppendingPathComponent:@"tdlib"],
        @"files_directory": [MGCachesDir() stringByAppendingPathComponent:@"files"],
        @"database_encryption_key": @"",
        @"use_file_database": @YES,
        @"use_chat_info_database": @YES,
        // База сообщений на диске позволяет TDLib выгружать сообщения из памяти
        @"use_message_database": @YES,
        @"use_secret_chats": @NO,
        @"api_id": @(MGApiId()),
        @"api_hash": MGApiHash(),
        @"system_language_code": lang,
        @"device_model": MGHardwareModel(),
        @"system_version": [@"OS X " stringByAppendingString:osVersion],
        @"application_version": appVersion,
    };
    [[MGTDClient shared] send:q handler:^(NSDictionary *r) {
        if (MGIsError(r)) {
            NSLog(@"setTdlibParameters: %@", r);
            [NC postNotificationName:MGAuthStateChangedNotification object:self
                            userInfo:@{@"state": self.authState ?: @{}, @"error": MGStr(r, @"message") ?: MGL(@"Ошибка")}];
            return;
        }
        [self applyOptions];
        [self applyProxySettings];
    }];
}

- (void)setOption:(NSString *)name bool:(BOOL)b {
    [[MGTDClient shared] send:@{@"@type": @"setOption", @"name": name,
                                @"value": @{@"@type": @"optionValueBoolean", @"value": @(b)}}];
}

- (void)applyOptions {
    [self setOption:@"use_storage_optimizer" bool:YES];
    [self setOption:@"disable_animated_emoji" bool:YES];   // всё равно не покажем (TGS)
    [self setOption:@"disable_top_chats" bool:YES];
    // Кэш файлов на диске: 1 ГБ на слабых маках, 3 ГБ на остальных (int64 передаём строкой)
    long long limit = MGIsLowMemoryMac() ? (1LL << 30) : (3LL << 30);
    [[MGTDClient shared] send:@{@"@type": @"setOption", @"name": @"storage_max_files_size",
        @"value": @{@"@type": @"optionValueInteger", @"value": [NSString stringWithFormat:@"%lld", limit]}}];
}

- (void)applyProxySettings {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSInteger type = [d integerForKey:MGDefaultsProxyType];
    NSString *server = [d stringForKey:MGDefaultsProxyServer] ?: @"";
    NSInteger port = [d integerForKey:MGDefaultsProxyPort];
    NSString *user = [d stringForKey:MGDefaultsProxyUser] ?: @"";
    NSString *pass = [d stringForKey:MGDefaultsProxyPass] ?: @"";
    MGTDClient *client = [MGTDClient shared];

    [client send:@{@"@type": @"getProxies"} handler:^(NSDictionary *r) {
        for (NSDictionary *p in MGArray(r, @"proxies")) {
            [client send:@{@"@type": @"removeProxy", @"proxy_id": @(MGInt(p, @"id"))}];
        }
        if (type == 0 || !server.length || port <= 0) {
            [client send:@{@"@type": @"disableProxy"}];
            return;
        }
        NSDictionary *ptype;
        if (type == 2) ptype = @{@"@type": @"proxyTypeMtproto", @"secret": pass};
        else if (type == 3) ptype = @{@"@type": @"proxyTypeHttp", @"username": user, @"password": pass, @"http_only": @NO};
        else ptype = @{@"@type": @"proxyTypeSocks5", @"username": user, @"password": pass};
        [client send:@{@"@type": @"addProxy",
                       @"proxy": @{@"@type": @"proxy", @"server": server, @"port": @(port), @"type": ptype},
                       @"enable": @YES, @"comment": @"MaveGram"}
             handler:^(NSDictionary *res) { if (MGIsError(res)) NSLog(@"addProxy: %@", res); }];
    }];
}

- (void)logOut {
    [[MGTDClient shared] send:@{@"@type": @"logOut"}];
}

- (void)resetApiCredentialsAndRestart {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d removeObjectForKey:MGDefaultsApiId];
    [d removeObjectForKey:MGDefaultsApiHash];
    // close -> authorizationStateClosed -> новый клиент -> снова WaitTdlibParameters
    [[MGTDClient shared] send:@{@"@type": @"close"}];
}

- (void)closeWithCompletion:(void (^)(void))done {
    if ([self.authStateType isEqualToString:@"authorizationStateClosed"] || !self.authStateType) {
        if (done) done();
        return;
    }
    _closeCompletion = [done copy];
    [[MGTDClient shared] send:@{@"@type": @"close"}];
}

#pragma mark - Accessors

- (MGChat *)chatWithId:(long long)chatId { return [_chats objectForKey:@(chatId)]; }
- (MGUser *)userWithId:(long long)userId { return [_users objectForKey:@(userId)]; }

- (NSArray *)sortedChats {
    if (!_sortedCache) {
        NSMutableArray *list = [NSMutableArray array];
        for (MGChat *c in [_chats objectEnumerator]) if (c.order != 0) [list addObject:c];
        [list sortUsingComparator:^NSComparisonResult(MGChat *a, MGChat *b) {
            if (a.order == b.order) return a.chatId < b.chatId ? NSOrderedDescending : NSOrderedAscending;
            return a.order < b.order ? NSOrderedDescending : NSOrderedAscending;
        }];
        _sortedCache = list;
    }
    return _sortedCache;
}

- (void)loadMoreChats {
    if (_loadingChats || _allChatsLoaded) return;
    if (![self.authStateType isEqualToString:@"authorizationStateReady"]) return;
    _loadingChats = YES;
    [[MGTDClient shared] send:@{@"@type": @"loadChats", @"chat_list": @{@"@type": @"chatListMain"}, @"limit": @50}
                      handler:^(NSDictionary *r) {
        self->_loadingChats = NO;
        if (MGIsError(r) && MGInt(r, @"code") == 404) self->_allChatsLoaded = YES;
    }];
}

- (int)serverNow { return (int)[[NSDate date] timeIntervalSince1970] + gServerTimeOffset; }

- (NSDictionary *)photoForSender:(long long)senderId isChat:(BOOL)isChat {
    return isChat ? [self chatWithId:senderId].photoSmall : [self userWithId:senderId].photoSmall;
}

- (NSDictionary *)supergroupStatus:(MGChat *)chat {
    return chat.supergroupId ? [_supergroupStatus objectForKey:@(chat.supergroupId)] : nil;
}

- (NSDictionary *)supergroupForChat:(MGChat *)chat {
    return chat.supergroupId ? [_supergroups objectForKey:@(chat.supergroupId)] : nil;
}

- (NSDictionary *)basicGroupForChat:(MGChat *)chat {
    return chat.basicGroupId ? [_basicGroups objectForKey:@(chat.basicGroupId)] : nil;
}

- (BOOL)hasLeftChat:(MGChat *)chat {
    NSString *st = MGType([self supergroupStatus:chat]);
    return [st isEqualToString:@"chatMemberStatusLeft"] || [st isEqualToString:@"chatMemberStatusBanned"];
}

- (BOOL)canPostInChat:(MGChat *)chat {
    if (!chat) return NO;
    if (chat.kind == MGChatKindPrivate || chat.kind == MGChatKindSecret) return YES;
    NSDictionary *status = [self supergroupStatus:chat];
    NSString *st = MGType(status);
    if ([st isEqualToString:@"chatMemberStatusCreator"]) return YES;
    if ([st isEqualToString:@"chatMemberStatusAdministrator"]) {
        return chat.kind == MGChatKindChannel ? MGBool(MGDict(status, @"rights"), @"can_post_messages") : YES;
    }
    if (chat.kind == MGChatKindChannel) return NO;          // подписчик (или статус ещё неизвестен)
    if ([self hasLeftChat:chat]) return NO;
    if ([st isEqualToString:@"chatMemberStatusRestricted"])
        return MGBool(MGDict(status, @"permissions"), @"can_send_basic_messages");
    if (chat.permissions) return MGBool(chat.permissions, @"can_send_basic_messages");
    return YES;
}

- (void)setChat:(MGChat *)chat muted:(BOOL)muted {
    NSMutableDictionary *s = [chat.notificationSettings mutableCopy] ?: [NSMutableDictionary dictionary];
    [s setObject:@"chatNotificationSettings" forKey:@"@type"];
    [s setObject:@NO forKey:@"use_default_mute_for"];
    [s setObject:@(muted ? 366 * 24 * 3600 : 0) forKey:@"mute_for"];
    [[MGTDClient shared] send:@{@"@type": @"setChatNotificationSettings", @"chat_id": @(chat.chatId),
                                @"notification_settings": s}];
}

- (BOOL)isChatMuted:(MGChat *)chat {
    if (!chat.useDefaultMute) return chat.muteFor > 0;
    NSString *scope = chat.kind == MGChatKindChannel ? @"channel" : (chat.kind == MGChatKindGroup ? @"group" : @"private");
    return [[_scopeMute objectForKey:scope] intValue] > 0;
}

- (int)totalUnread {
    int n = 0;
    for (MGChat *c in [_chats objectEnumerator]) {
        if (c.order != 0 && ![self isChatMuted:c]) n += c.unreadCount;
    }
    return n;
}

- (NSString *)actionTextForChat:(long long)chatId {
    NSDictionary *a = [_actions objectForKey:@(chatId)];
    if (!a) return nil;
    if ([[a objectForKey:@"until"] doubleValue] < [NSDate timeIntervalSinceReferenceDate]) {
        [_actions removeObjectForKey:@(chatId)];
        return nil;
    }
    return [a objectForKey:@"text"];
}

- (NSString *)subtitleForChat:(MGChat *)chat {
    NSString *action = [self actionTextForChat:chat.chatId];
    if (action) return action;
    switch (chat.kind) {
        case MGChatKindPrivate:
        case MGChatKindSecret: {
            if (chat.privateUserId == self.myUserId) return @"";
            MGUser *u = [self userWithId:chat.privateUserId];
            return u ? [u statusText] : @"";
        }
        case MGChatKindGroup: return MGL(@"группа");
        case MGChatKindChannel: return MGL(@"канал");
    }
    return @"";
}

#pragma mark - Files

- (NSString *)localPathForFile:(NSDictionary *)file {
    NSNumber *fid = @(MGInt(file, @"id"));
    NSString *p = [_filePaths objectForKey:fid];
    if (p) return p;
    NSDictionary *local = MGDict(file, @"local");
    if (MGBool(local, @"is_downloading_completed")) {
        p = MGStr(local, @"path");
        if (p.length && [[NSFileManager defaultManager] fileExistsAtPath:p]) {
            [_filePaths setObject:p forKey:fid];
            return p;
        }
    }
    return nil;
}

- (void)fireFile:(NSNumber *)fid path:(NSString *)path {
    [_filePaths setObject:path forKey:fid];
    NSArray *waiters = [_fileWaiters objectForKey:fid];
    if (!waiters) return;
    [_fileWaiters removeObjectForKey:fid];
    for (MGFileCompletion c in waiters) c(path);
}

- (void)fetchFile:(NSDictionary *)file priority:(int)priority completion:(MGFileCompletion)completion {
    if (!file) return;
    NSString *path = [self localPathForFile:file];
    if (path) { if (completion) completion(path); return; }
    NSNumber *fid = @(MGInt(file, @"id"));
    if ([_failedFiles containsObject:fid]) return;
    NSMutableArray *waiters = [_fileWaiters objectForKey:fid];
    BOOL first = (waiters == nil);
    if (!waiters) { waiters = [NSMutableArray array]; [_fileWaiters setObject:waiters forKey:fid]; }
    if (completion) [waiters addObject:[completion copy]];
    if (!first) return;
    [[MGTDClient shared] send:@{@"@type": @"downloadFile", @"file_id": fid, @"priority": @(MAX(1, MIN(32, priority))),
                                @"offset": @0, @"limit": @0, @"synchronous": @NO}
                      handler:^(NSDictionary *r) {
        if (MGIsError(r)) {
            [self->_fileWaiters removeObjectForKey:fid];
            [self->_failedFiles addObject:fid];
            return;
        }
        NSString *p = [self localPathForFile:r];
        if (p) [self fireFile:fid path:p];
    }];
}

#pragma mark - Chat list helpers

- (void)markListDirty {
    _sortedCache = nil;
    if (_listChangeScheduled) return;
    _listChangeScheduled = YES;
    [self performSelector:@selector(postListChanged) withObject:nil afterDelay:0.25
                  inModes:@[NSRunLoopCommonModes]];
}

- (void)postListChanged {
    _listChangeScheduled = NO;
    [NC postNotificationName:MGChatListChangedNotification object:self];
}

- (void)chatChanged:(MGChat *)chat {
    [self markListDirty];
    [NC postNotificationName:MGChatChangedNotification object:chat];
}

- (void)applyPositions:(NSArray *)positions toChat:(MGChat *)chat {
    for (NSDictionary *p in positions) [self applyPosition:p toChat:chat];
}

static NSString *MGListKey(NSDictionary *list) {
    NSString *t = MGType(list);
    if ([t isEqualToString:@"chatListArchive"]) return @"archive";
    if ([t isEqualToString:@"chatListFolder"]) return [NSString stringWithFormat:@"f%d", MGInt(list, @"chat_folder_id")];
    return nil;
}

static NSDictionary *MGListForKey(NSString *key) {
    if ([key isEqualToString:@"archive"]) return @{@"@type": @"chatListArchive"};
    if ([key hasPrefix:@"f"]) return @{@"@type": @"chatListFolder", @"chat_folder_id": @([[key substringFromIndex:1] intValue])};
    return @{@"@type": @"chatListMain"};
}

- (NSArray *)chatFolders { return _chatFolders ?: @[]; }

- (NSArray *)sortedChatsInList:(NSString *)key {
    if (!key) return [self sortedChats];
    NSMutableArray *list = [NSMutableArray array];
    for (MGChat *c in [_chats objectEnumerator]) if ([[c.listOrders objectForKey:key] longLongValue] != 0) [list addObject:c];
    [list sortUsingComparator:^NSComparisonResult(MGChat *a, MGChat *b) {
        long long oa = [[a.listOrders objectForKey:key] longLongValue], ob = [[b.listOrders objectForKey:key] longLongValue];
        if (oa == ob) return a.chatId < b.chatId ? NSOrderedDescending : NSOrderedAscending;
        return oa < ob ? NSOrderedDescending : NSOrderedAscending;
    }];
    return list;
}

- (void)loadChatsInList:(NSString *)key {
    if (!key) { [self loadMoreChats]; return; }
    if (!_listsLoading) { _listsLoading = [NSMutableSet set]; _listsComplete = [NSMutableSet set]; }
    if ([_listsLoading containsObject:key] || [_listsComplete containsObject:key]) return;
    if (![self.authStateType isEqualToString:@"authorizationStateReady"]) return;
    [_listsLoading addObject:key];
    [[MGTDClient shared] send:@{@"@type": @"loadChats", @"chat_list": MGListForKey(key), @"limit": @100}
                      handler:^(NSDictionary *r) {
        [self->_listsLoading removeObject:key];
        if (MGIsError(r) && MGInt(r, @"code") == 404) [self->_listsComplete addObject:key];
    }];
}

- (void)applyPosition:(NSDictionary *)p toChat:(MGChat *)chat {
    NSString *key = MGListKey(MGDict(p, @"list"));
    if (key) {
        if (!chat.listOrders) chat.listOrders = [NSMutableDictionary dictionary];
        long long order = MGLong(p, @"order");
        if (order) [chat.listOrders setObject:@(order) forKey:key];
        else [chat.listOrders removeObjectForKey:key];
        return;
    }
    if (![MGType(MGDict(p, @"list")) isEqualToString:@"chatListMain"]) return;
    chat.order = MGLong(p, @"order");
    chat.pinned = MGBool(p, @"is_pinned");
}

- (void)applyLastMessage:(NSDictionary *)m toChat:(MGChat *)chat {
    if (!m) {
        chat.lastText = nil; chat.lastDate = 0; chat.lastSender = nil; chat.lastMessageId = 0;
        return;
    }
    chat.lastMessageId = MGLong(m, @"id");
    chat.lastText = [[MGContentSummary(MGDict(m, @"content")) stringByReplacingOccurrencesOfString:@"\n" withString:@" "] copy];
    if (chat.lastText.length > 160) chat.lastText = [chat.lastText substringToIndex:160];  // в списке длиннее не видно
    chat.lastDate = MGInt(m, @"date");
    chat.lastOutgoing = MGBool(m, @"is_outgoing");
    if (chat.lastOutgoing && chat.kind != MGChatKindChannel) chat.lastSender = MGL(@"Вы");
    else if (chat.kind == MGChatKindGroup) {
        NSDictionary *s = MGDict(m, @"sender_id");
        if ([MGType(s) isEqualToString:@"messageSenderUser"]) chat.lastSender = [self userWithId:MGLong(s, @"user_id")].firstName;
        else chat.lastSender = nil;
    } else chat.lastSender = nil;
}

- (void)applyNotificationSettings:(NSDictionary *)s toChat:(MGChat *)chat {
    chat.notificationSettings = s;
    chat.useDefaultMute = MGBool(s, @"use_default_mute_for");
    chat.muteFor = MGInt(s, @"mute_for");
}

#pragma mark - Updates

- (void)handleUpdate:(NSDictionary *)u {
    NSString *t = MGType(u);

    if ([t isEqualToString:@"updateFile"]) {
        NSDictionary *f = MGDict(u, @"file");
        NSString *p = [self localPathForFile:f];
        if (p) [self fireFile:@(MGInt(f, @"id")) path:p];
        return;
    }
    if ([t isEqualToString:@"updateUser"]) {
        NSDictionary *ju = MGDict(u, @"user");
        NSNumber *uid = @(MGLong(ju, @"id"));
        MGUser *user = [_users objectForKey:uid];
        if (!user) { user = [MGUser new]; [_users setObject:user forKey:uid]; }
        [user updateFromJSON:ju];
        [NC postNotificationName:MGUserChangedNotification object:user];
        return;
    }
    if ([t isEqualToString:@"updateUserStatus"]) {
        MGUser *user = [self userWithId:MGLong(u, @"user_id")];
        [user updateStatusFromJSON:MGDict(u, @"status")];
        if (user) [NC postNotificationName:MGUserChangedNotification object:user];
        return;
    }
    if ([t isEqualToString:@"updateSupergroup"]) {
        NSDictionary *sg = MGDict(u, @"supergroup");
        long long sid = MGLong(sg, @"id");
        NSDictionary *status = MGDict(sg, @"status");
        if (!sid || !status) return;
        if (!_supergroupStatus) _supergroupStatus = [NSMutableDictionary dictionary];
        if (!_supergroups) _supergroups = [NSMutableDictionary dictionary];
        [_supergroups setObject:sg forKey:@(sid)];
        NSDictionary *old = [_supergroupStatus objectForKey:@(sid)];
        [_supergroupStatus setObject:status forKey:@(sid)];
        if (old && ![old isEqualToDictionary:status]) {
            for (MGChat *c in [_chats objectEnumerator]) if (c.supergroupId == sid) [self chatChanged:c];
        }
        return;
    }
    if ([t isEqualToString:@"updateChatFolders"]) {
        NSMutableArray *folders = [NSMutableArray array];
        for (NSDictionary *f in MGArray(u, @"chat_folders")) {
            // 1.8.72: name.text.text; старые версии: title
            NSString *title = MGStr(MGDict(MGDict(f, @"name"), @"text"), @"text") ?: MGStr(f, @"title") ?: MGL(@"Папка");
            [folders addObject:@{@"id": @(MGInt(f, @"id")), @"title": title}];
        }
        _chatFolders = folders;
        [NC postNotificationName:MGChatFoldersChangedNotification object:self];
        return;
    }
    if ([t isEqualToString:@"updateBasicGroup"]) {
        NSDictionary *bg = MGDict(u, @"basic_group");
        if (!_basicGroups) _basicGroups = [NSMutableDictionary dictionary];
        if (MGLong(bg, @"id")) [_basicGroups setObject:bg forKey:@(MGLong(bg, @"id"))];
        return;
    }
    if ([t isEqualToString:@"updateChatPermissions"]) {
        MGChat *c = [self chatWithId:MGLong(u, @"chat_id")];
        c.permissions = MGDict(u, @"permissions");
        if (c) [self chatChanged:c];
        return;
    }
    if ([t isEqualToString:@"updateNewChat"]) {
        NSDictionary *jc = MGDict(u, @"chat");
        MGChat *chat = [MGChat new];
        chat.chatId = MGLong(jc, @"id");
        NSDictionary *type = MGDict(jc, @"type");
        NSString *tt = MGType(type);
        if ([tt isEqualToString:@"chatTypePrivate"]) { chat.kind = MGChatKindPrivate; chat.privateUserId = MGLong(type, @"user_id"); }
        else if ([tt isEqualToString:@"chatTypeSecret"]) { chat.kind = MGChatKindSecret; chat.privateUserId = MGLong(type, @"user_id"); }
        else if ([tt isEqualToString:@"chatTypeSupergroup"] && MGBool(type, @"is_channel")) chat.kind = MGChatKindChannel;
        else chat.kind = MGChatKindGroup;
        if ([tt isEqualToString:@"chatTypeSupergroup"]) chat.supergroupId = MGLong(type, @"supergroup_id");
        if ([tt isEqualToString:@"chatTypeBasicGroup"]) chat.basicGroupId = MGLong(type, @"basic_group_id");
        chat.permissions = MGDict(jc, @"permissions");
        chat.title = (chat.privateUserId && chat.privateUserId == _myUserId) ? MGL(@"Избранное") : MGStr(jc, @"title");
        chat.photoSmall = MGDict(MGDict(jc, @"photo"), @"small");
        chat.unreadCount = MGInt(jc, @"unread_count");
        chat.mentionCount = MGInt(jc, @"unread_mention_count");
        chat.markedUnread = MGBool(jc, @"is_marked_as_unread");
        chat.lastReadInboxId = MGLong(jc, @"last_read_inbox_message_id");
        chat.lastReadOutboxId = MGLong(jc, @"last_read_outbox_message_id");
        [self applyNotificationSettings:MGDict(jc, @"notification_settings") toChat:chat];
        [self applyPositions:MGArray(jc, @"positions") toChat:chat];
        [_chats setObject:chat forKey:@(chat.chatId)];
        [self applyLastMessage:MGDict(jc, @"last_message") toChat:chat];
        [self markListDirty];
        return;
    }

    long long chatId = MGLong(u, @"chat_id");
    MGChat *chat = chatId ? [self chatWithId:chatId] : nil;

    if ([t isEqualToString:@"updateChatTitle"]) {
        if (!chat) return;
        chat.title = (chat.privateUserId && chat.privateUserId == _myUserId) ? MGL(@"Избранное") : MGStr(u, @"title");
        [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateChatPhoto"]) {
        chat.photoSmall = MGDict(MGDict(u, @"photo"), @"small");
        if (chat) [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateChatPosition"]) {
        [self applyPosition:MGDict(u, @"position") toChat:chat];
        [self markListDirty];
    } else if ([t isEqualToString:@"updateChatLastMessage"]) {
        if (!chat) return;
        [self applyLastMessage:MGDict(u, @"last_message") toChat:chat];
        [self applyPositions:MGArray(u, @"positions") toChat:chat];
        [self markListDirty];
    } else if ([t isEqualToString:@"updateChatDraftMessage"]) {
        [self applyPositions:MGArray(u, @"positions") toChat:chat];
        [self markListDirty];
    } else if ([t isEqualToString:@"updateChatReadInbox"]) {
        chat.unreadCount = MGInt(u, @"unread_count");
        chat.lastReadInboxId = MGLong(u, @"last_read_inbox_message_id");
        if (chat) [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateChatReadOutbox"]) {
        chat.lastReadOutboxId = MGLong(u, @"last_read_outbox_message_id");
        if (chat) [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateChatUnreadMentionCount"] || [t isEqualToString:@"updateMessageMentionRead"]) {
        // Второе приходит, когда прочитано конкретное сообщение с упоминанием
        chat.mentionCount = MGInt(u, @"unread_mention_count");
        [self markListDirty];
        [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateChatIsMarkedAsUnread"]) {
        chat.markedUnread = MGBool(u, @"is_marked_as_unread");
        [self markListDirty];
    } else if ([t isEqualToString:@"updateChatNotificationSettings"]) {
        [self applyNotificationSettings:MGDict(u, @"notification_settings") toChat:chat];
        [self markListDirty];
        if (chat) [self chatChanged:chat];
    } else if ([t isEqualToString:@"updateScopeNotificationSettings"]) {
        NSString *st = MGType(MGDict(u, @"scope"));
        NSString *key = [st hasSuffix:@"ChannelChats"] ? @"channel" : ([st hasSuffix:@"GroupChats"] ? @"group" : @"private");
        [_scopeMute setObject:@(MGInt(MGDict(u, @"notification_settings"), @"mute_for")) forKey:key];
        [self markListDirty];
    } else if ([t isEqualToString:@"updateNewMessage"]) {
        [NC postNotificationName:MGNewMessageNotification object:self userInfo:@{@"message": MGDict(u, @"message") ?: @{}}];
    } else if ([t isEqualToString:@"updateMessageSendSucceeded"] || [t isEqualToString:@"updateMessageSendFailed"]) {
        NSDictionary *m = MGDict(u, @"message");
        if (!m) return;
        [NC postNotificationName:MGMessageSentNotification object:self
                        userInfo:@{@"message": m, @"old_id": @(MGLong(u, @"old_message_id"))}];
    } else if ([t isEqualToString:@"updateDeleteMessages"]) {
        if (MGBool(u, @"from_cache")) return;   // просто выгружены из памяти — не удалены
        [NC postNotificationName:MGMessagesDeletedNotification object:self
                        userInfo:@{@"chat_id": @(chatId), @"ids": MGArray(u, @"message_ids") ?: @[]}];
    } else if ([t isEqualToString:@"updateMessageContent"]) {
        NSDictionary *c = MGDict(u, @"new_content");
        if (!c) return;
        [NC postNotificationName:MGMessageContentNotification object:self
                        userInfo:@{@"chat_id": @(chatId), @"message_id": @(MGLong(u, @"message_id")), @"content": c}];
    } else if ([t isEqualToString:@"updateChatAction"]) {
        [self handleChatAction:u chatId:chatId];
    } else if ([t isEqualToString:@"updateOption"]) {
        if ([MGStr(u, @"name") isEqualToString:@"unix_time"]) {
            long long st = MGLong(MGDict(u, @"value"), @"value");
            if (st > 0) gServerTimeOffset = (int)(st - (long long)[[NSDate date] timeIntervalSince1970]);
        }
        if ([MGStr(u, @"name") isEqualToString:@"my_id"]) {
            _myUserId = MGLong(MGDict(u, @"value"), @"value");
            for (MGChat *c in [_chats objectEnumerator]) {
                if (c.privateUserId == _myUserId && c.kind == MGChatKindPrivate) c.title = MGL(@"Избранное");
            }
        }
    } else if ([t isEqualToString:@"updateConnectionState"]) {
        NSString *st = MGType(MGDict(u, @"state"));
        if ([st isEqualToString:@"connectionStateWaitingForNetwork"]) _connectionState = MGL(@"Ожидание сети…");
        else if ([st isEqualToString:@"connectionStateConnectingToProxy"]) _connectionState = MGL(@"Подключение к прокси…");
        else if ([st isEqualToString:@"connectionStateConnecting"]) _connectionState = MGL(@"Соединение…");
        else if ([st isEqualToString:@"connectionStateUpdating"]) _connectionState = MGL(@"Обновление…");
        else _connectionState = nil;
        [NC postNotificationName:MGConnectionChangedNotification object:self];
    } else if ([t isEqualToString:@"updateAuthorizationState"]) {
        [self handleAuthState:MGDict(u, @"authorization_state")];
    }
}

- (void)handleChatAction:(NSDictionary *)u chatId:(long long)chatId {
    NSString *at = MGType(MGDict(u, @"action"));
    if ([at isEqualToString:@"chatActionCancel"]) {
        [_actions removeObjectForKey:@(chatId)];
    } else {
        NSString *text = MGL(@"что-то делает…");
        if ([at isEqualToString:@"chatActionTyping"]) text = MGL(@"печатает…");
        else if ([at hasPrefix:@"chatActionRecordingVoice"]) text = MGL(@"записывает аудио…");
        else if ([at hasPrefix:@"chatActionRecordingVideo"]) text = MGL(@"записывает видео…");
        else if ([at hasPrefix:@"chatActionUploadingPhoto"]) text = MGL(@"отправляет фото…");
        else if ([at hasPrefix:@"chatActionUploading"]) text = MGL(@"отправляет файл…");
        else if ([at hasPrefix:@"chatActionChoosingSticker"]) text = MGL(@"выбирает стикер…");
        MGChat *chat = [self chatWithId:chatId];
        NSDictionary *sender = MGDict(u, @"sender_id");
        if (chat.kind == MGChatKindGroup && [MGType(sender) isEqualToString:@"messageSenderUser"]) {
            NSString *name = [self userWithId:MGLong(sender, @"user_id")].firstName;
            if (name.length) text = [NSString stringWithFormat:@"%@ %@", name, text];
        }
        [_actions setObject:@{@"text": text, @"until": @([NSDate timeIntervalSinceReferenceDate] + 6)} forKey:@(chatId)];
        // Через 6 секунд действие протухнет — перерисуем шапку
        [self performSelector:@selector(postChatAction:) withObject:@(chatId) afterDelay:6.1];
    }
    [self postChatAction:@(chatId)];
}

- (void)postChatAction:(NSNumber *)chatId {
    [NC postNotificationName:MGChatActionNotification object:chatId];
}

- (void)handleAuthState:(NSDictionary *)state {
    _authState = state;
    _authStateType = MGType(state);
    NSString *t = _authStateType;

    if ([t isEqualToString:@"authorizationStateWaitTdlibParameters"]) {
        if ([self hasApiCredentials]) [self sendTdlibParameters];
    } else if ([t isEqualToString:@"authorizationStateReady"]) {
        _allChatsLoaded = NO;
        [self loadMoreChats];
    } else if ([t isEqualToString:@"authorizationStateClosed"]) {
        if (_closeCompletion) {
            void (^c)(void) = _closeCompletion;
            _closeCompletion = nil;
            c();
            return;
        }
        // После выхода из аккаунта — новый клиент, чтобы можно было войти снова
        [self resetState];
        [[MGTDClient shared] startNewClient];
    }
    [NC postNotificationName:MGAuthStateChangedNotification object:self userInfo:@{@"state": state ?: @{}}];
}

@end
