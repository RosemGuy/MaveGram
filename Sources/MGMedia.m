//
//  MGMedia.m
//

#import "MGMedia.h"
#import "MGModels.h"
#import "MGStore.h"
#import "MGTDClient.h"
#import "MGUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#include <dlfcn.h>

NSString *const MGAudioPlayerChangedNotification = @"MGAudioPlayerChanged";

#pragma mark - Opus

typedef void OpusDecoder;
typedef OpusDecoder *(*MGOpusCreateFn)(int32_t, int, int *);
typedef int (*MGOpusDecodeFn)(OpusDecoder *, const unsigned char *, int32_t, int16_t *, int, int);
typedef void (*MGOpusDestroyFn)(OpusDecoder *);
static MGOpusCreateFn gOpusCreate;
static MGOpusDecodeFn gOpusDecode;
static MGOpusDestroyFn gOpusDestroy;

static BOOL MGLoadOpus(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *paths = [NSMutableArray array];
        NSString *fw = [[NSBundle mainBundle] privateFrameworksPath];
        if (fw) [paths addObject:[fw stringByAppendingPathComponent:@"libopus.dylib"]];
        [paths addObject:@"/opt/local/lib/libopus.dylib"];
        [paths addObject:@"/usr/local/lib/libopus.dylib"];
        for (NSString *p in paths) {
            void *h = dlopen([p fileSystemRepresentation], RTLD_NOW | RTLD_LOCAL);
            if (!h) continue;
            gOpusCreate = (MGOpusCreateFn)dlsym(h, "opus_decoder_create");
            gOpusDecode = (MGOpusDecodeFn)dlsym(h, "opus_decode");
            gOpusDestroy = (MGOpusDestroyFn)dlsym(h, "opus_decoder_destroy");
            if (gOpusCreate && gOpusDecode && gOpusDestroy) break;
            gOpusCreate = NULL; gOpusDecode = NULL; gOpusDestroy = NULL;
        }
    });
    return gOpusCreate != NULL;
}

static void MGPutLE32(NSMutableData *d, uint32_t v) { uint8_t b[4] = {v, v >> 8, v >> 16, v >> 24}; [d appendBytes:b length:4]; }
static void MGPutLE16(NSMutableData *d, uint16_t v) { uint8_t b[2] = {v, v >> 8}; [d appendBytes:b length:2]; }

// Ogg Opus → WAV (моно, 24 кГц, 16 бит) целиком в памяти. Голосовые короткие,
// минута — около 2.8 МБ; ограничиваем 15 минутами.
static NSData *MGDecodeOggOpusToWAV(NSData *ogg) {
    if (!MGLoadOpus() || ogg.length < 28) return nil;
    const uint8_t *b = ogg.bytes;
    NSUInteger n = ogg.length, pos = 0;
    const int rate = 24000;
    int err = 0;
    OpusDecoder *dec = gOpusCreate(rate, 1, &err);
    if (!dec || err != 0) return nil;
    NSMutableData *pcm = [NSMutableData data];
    NSMutableData *packet = [NSMutableData data];
    int16_t frame[5760];
    int packetIndex = 0, preSkip = 0;
    const NSUInteger maxBytes = 15 * 60 * rate * 2;
    while (pos + 27 <= n) {
        if (memcmp(b + pos, "OggS", 4) != 0) break;
        uint8_t segs = b[pos + 26];
        NSUInteger tablePos = pos + 27, dataPos = tablePos + segs;
        if (dataPos > n) break;
        for (int i = 0; i < segs; i++) {
            uint8_t lace = b[tablePos + i];
            if (dataPos + lace > n) { lace = 0; }
            [packet appendBytes:b + dataPos length:lace];
            dataPos += lace;
            if (lace < 255) {   // пакет закончился
                if (packetIndex == 0) {
                    if (packet.length >= 12 && memcmp(packet.bytes, "OpusHead", 8) == 0) {
                        const uint8_t *h = packet.bytes;
                        preSkip = (h[10] | (h[11] << 8)) / 2;   // в отсчётах 48 кГц → 24 кГц
                    }
                } else if (packetIndex >= 2 && packet.length) {
                    int got = gOpusDecode(dec, packet.bytes, (int32_t)packet.length, frame, 5760, 0);
                    if (got > 0) {
                        int skip = MIN(preSkip, got);
                        preSkip -= skip;
                        [pcm appendBytes:frame + skip length:(NSUInteger)(got - skip) * 2];
                    }
                }
                packetIndex++;
                [packet setLength:0];
                if (pcm.length > maxBytes) break;
            }
        }
        pos = dataPos;
        if (pcm.length > maxBytes) break;
    }
    gOpusDestroy(dec);
    if (!pcm.length) return nil;
    NSMutableData *wav = [NSMutableData dataWithCapacity:pcm.length + 44];
    [wav appendBytes:"RIFF" length:4]; MGPutLE32(wav, (uint32_t)(36 + pcm.length));
    [wav appendBytes:"WAVEfmt " length:8]; MGPutLE32(wav, 16);
    MGPutLE16(wav, 1); MGPutLE16(wav, 1); MGPutLE32(wav, rate); MGPutLE32(wav, rate * 2);
    MGPutLE16(wav, 2); MGPutLE16(wav, 16);
    [wav appendBytes:"data" length:4]; MGPutLE32(wav, (uint32_t)pcm.length);
    [wav appendData:pcm];
    return wav;
}

NSArray *MGDecodeWaveform(NSString *base64) {
    if (!base64.length) return nil;
    NSData *d = nil;
    if ([NSData instancesRespondToSelector:@selector(initWithBase64EncodedString:options:)])
        d = [[NSData alloc] initWithBase64EncodedString:base64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        d = [[NSData alloc] initWithBase64Encoding:base64];
#pragma clang diagnostic pop
    }
    if (!d.length) return nil;
    const uint8_t *b = d.bytes;
    NSUInteger count = d.length * 8 / 5;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        NSUInteger bit = i * 5, byte = bit / 8, shift = bit % 8;
        unsigned v = b[byte] | (byte + 1 < d.length ? b[byte + 1] << 8 : 0);
        [out addObject:@((v >> shift) & 31)];
    }
    return out;
}

#pragma mark - Audio player

@interface MGAudioPlayer () <AVAudioPlayerDelegate>
@end

@implementation MGAudioPlayer {
    AVAudioPlayer *_player;
    long long _chatId, _messageId, _loadingId;
    NSTimer *_timer;
}

+ (MGAudioPlayer *)shared {
    static MGAudioPlayer *p;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [MGAudioPlayer new]; });
    return p;
}

+ (BOOL)canDecodeOpus { return MGLoadOpus(); }

- (void)notify:(long long)mid {
    if (!mid) return;
    [[NSNotificationCenter defaultCenter] postNotificationName:MGAudioPlayerChangedNotification object:self
                                                      userInfo:@{@"message_id": @(mid)}];
}

- (BOOL)isCurrent:(MGMessage *)m { return m && m.messageId == _messageId && m.chatId == _chatId && _player; }
- (BOOL)isPlaying:(MGMessage *)m { return [self isCurrent:m] && _player.playing; }
- (BOOL)isLoading:(MGMessage *)m { return m && m.messageId == _loadingId; }
- (double)progressFor:(MGMessage *)m {
    if (![self isCurrent:m] || _player.duration <= 0) return -1;
    return _player.currentTime / _player.duration;
}
- (double)currentTimeFor:(MGMessage *)m { return [self isCurrent:m] ? _player.currentTime : 0; }

- (void)seek:(MGMessage *)m toFraction:(double)f {
    if (![self isCurrent:m]) return;
    _player.currentTime = MAX(0, MIN(1, f)) * _player.duration;
    [self notify:_messageId];
}

- (void)stop {
    long long old = _messageId;
    [_player stop];
    _player = nil;
    _messageId = 0;
    [_timer invalidate]; _timer = nil;
    [self notify:old];
}

- (void)tick:(NSTimer *)t { [self notify:_messageId]; }

- (void)startTimer {
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:0.15 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)toggleMessage:(MGMessage *)m {
    if ([self isCurrent:m]) {
        if (_player.playing) { [_player pause]; [_timer invalidate]; _timer = nil; }
        else { [_player play]; [self startTimer]; }
        [self notify:_messageId];
        return;
    }
    [self stop];
    NSDictionary *file = m.audioFile;
    if (!file) return;
    long long mid = m.messageId, cid = m.chatId;
    BOOL voice = m.audioIsVoice;
    _loadingId = mid;
    [self notify:mid];
    [[MGStore shared] fetchFile:file priority:32 completion:^(NSString *path) {
        if (self->_loadingId != mid) return;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSData *data = nil;
            NSData *raw = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
            if (raw.length >= 4 && memcmp(raw.bytes, "OggS", 4) == 0) data = MGDecodeOggOpusToWAV(raw);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_loadingId != mid) return;
                self->_loadingId = 0;
                NSError *err = nil;
                AVAudioPlayer *p = data ? [[AVAudioPlayer alloc] initWithData:data error:&err]
                                        : [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&err];
                if (!p) {
                    [self notify:mid];
                    // Нечем декодировать (нет libopus) — отдаём системе
                    [[NSWorkspace sharedWorkspace] openFile:path];
                    return;
                }
                p.delegate = self;
                self->_player = p;
                self->_messageId = mid;
                self->_chatId = cid;
                [p play];
                [self startTimer];
                [self notify:mid];
                if (voice) [[MGTDClient shared] send:@{@"@type": @"openMessageContent", @"chat_id": @(cid), @"message_id": @(mid)}];
            });
        });
    }];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag { [self stop]; }

@end

#pragma mark - Video window

@implementation MGVideoWindow {
    NSView *_playerView;
    id _player;   // AVPlayer или QTMovie
}

+ (MGVideoWindow *)shared {
    static MGVideoWindow *w;
    if (!w) w = [MGVideoWindow new];
    return w;
}

- (id)init {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 400)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
                                                backing:NSBackingStoreBuffered defer:YES];
    w.releasedWhenClosed = NO;
    w.backgroundColor = [NSColor blackColor];
    w.minSize = NSMakeSize(240, 180);
    self = [super initWithWindow:w];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowWillClose:)
                                                 name:NSWindowWillCloseNotification object:w];
    return self;
}

- (void)windowWillClose:(NSNotification *)n {
    // У AVPlayer и QTMovie одинаковые имена методов — вызываем через objc_msgSend
    if ([_player respondsToSelector:@selector(pause)]) ((void (*)(id, SEL))objc_msgSend)(_player, @selector(pause));
    if ([_player respondsToSelector:@selector(stop)]) ((void (*)(id, SEL))objc_msgSend)(_player, @selector(stop));
    [_playerView removeFromSuperview];
    _playerView = nil;
    _player = nil;
}

- (void)playFileAtPath:(NSString *)path title:(NSString *)title size:(NSSize)size {
    [[MGAudioPlayer shared] stop];
    [self windowWillClose:nil];
    NSURL *url = [NSURL fileURLWithPath:path];
    NSWindow *w = self.window;
    w.title = title.length ? title : MGL(@"Видео");

    // Размер окна — по видео, но не больше 3/4 экрана
    NSRect vis = [[NSScreen mainScreen] visibleFrame];
    if (size.width < 1 || size.height < 1) size = NSMakeSize(640, 360);
    CGFloat s = MIN(1, MIN(vis.size.width * 0.75 / size.width, vis.size.height * 0.75 / size.height));
    s = MAX(s, MIN(1.5, 320 / MAX(size.width, size.height)));
    NSSize content = NSMakeSize(round(size.width * s), round(size.height * s));
    [w setContentSize:content];
    [w setContentAspectRatio:content];
    NSView *cv = w.contentView;

    // 10.9+: AVPlayerView со стандартными элементами управления
    [[NSBundle bundleWithPath:@"/System/Library/Frameworks/AVKit.framework"] load];
    Class pv = NSClassFromString(@"AVPlayerView");
    if (pv) {
        AVPlayer *player = [AVPlayer playerWithURL:url];
        NSView *v = [[pv alloc] initWithFrame:cv.bounds];
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [v setValue:player forKey:@"player"];
        [cv addSubview:v];
        _playerView = v;
        _player = player;
        [player play];
    } else {
        // 10.8: QTMovieView (QTKit умеет H.264/MP4)
        [[NSBundle bundleWithPath:@"/System/Library/Frameworks/QTKit.framework"] load];
        Class movieClass = NSClassFromString(@"QTMovie"), viewClass = NSClassFromString(@"QTMovieView");
        if (!movieClass || !viewClass) { [[NSWorkspace sharedWorkspace] openFile:path]; return; }
        NSError *err = nil;
        id movie = ((id (*)(id, SEL, id, NSError **))objc_msgSend)(movieClass, NSSelectorFromString(@"movieWithURL:error:"), url, &err);
        if (!movie) { [[NSWorkspace sharedWorkspace] openFile:path]; return; }
        NSView *v = [[viewClass alloc] initWithFrame:cv.bounds];
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [v setValue:movie forKey:@"movie"];
        [v setValue:@YES forKey:@"controllerVisible"];
        [v setValue:@YES forKey:@"preservesAspectRatio"];
        [cv addSubview:v];
        _playerView = v;
        _player = movie;
        ((void (*)(id, SEL))objc_msgSend)(movie, @selector(play));
    }
    if (![w isVisible]) [w center];
    [self showWindow:nil];
}

@end
