//
//  MGVideoNote.m
//

#import "MGVideoNote.h"
#import "MGUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

const int MGVideoNoteSide = 384;
const NSTimeInterval MGVideoNoteMaxDuration = 60;

#pragma mark - Writer

@implementation MGVideoNoteWriter {
    AVAssetWriter *_writer;
    AVAssetWriterInput *_vIn, *_aIn;
    BOOL _started, _finished;
    CMTime _start, _last;
}

- (id)initWithPath:(NSString *)path audio:(BOOL)audio {
    if (!(self = [super init])) return nil;
    _path = [path copy];
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    NSError *err = nil;
    _writer = [[AVAssetWriter alloc] initWithURL:[NSURL fileURLWithPath:path] fileType:AVFileTypeMPEG4 error:&err];
    if (!_writer) { NSLog(@"MGVideoNoteWriter: %@", err); return nil; }
    _writer.shouldOptimizeForNetworkUse = YES;

    // Квадрат 384×384: кадр камеры (4:3 / 16:9) заполняет его с обрезкой краёв
    NSDictionary *video = @{AVVideoCodecKey: AVVideoCodecH264,
                            AVVideoWidthKey: @(MGVideoNoteSide), AVVideoHeightKey: @(MGVideoNoteSide),
                            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
                            AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(900000),
                                                               AVVideoMaxKeyFrameIntervalKey: @(60),
                                                               AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel}};
    _vIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:video];
    _vIn.expectsMediaDataInRealTime = YES;
    if ([_writer canAddInput:_vIn]) [_writer addInput:_vIn]; else return nil;

    if (audio) {
        AudioChannelLayout acl;
        memset(&acl, 0, sizeof(acl));
        acl.mChannelLayoutTag = kAudioChannelLayoutTag_Mono;
        NSDictionary *a = @{AVFormatIDKey: @(kAudioFormatMPEG4AAC), AVNumberOfChannelsKey: @1,
                            AVSampleRateKey: @44100, AVEncoderBitRateKey: @64000,
                            AVChannelLayoutKey: [NSData dataWithBytes:&acl length:sizeof(acl)]};
        _aIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:a];
        _aIn.expectsMediaDataInRealTime = YES;
        if ([_writer canAddInput:_aIn]) [_writer addInput:_aIn]; else _aIn = nil;
    }
    return self;
}

- (void)appendVideo:(CMSampleBufferRef)sb {
    if (_finished) return;
    CMTime pts = CMSampleBufferGetPresentationTimeStamp(sb);
    if (!_started) {
        if (![_writer startWriting]) { NSLog(@"MGVideoNoteWriter start: %@", _writer.error); _finished = YES; return; }
        [_writer startSessionAtSourceTime:pts];
        _start = _last = pts;
        _started = YES;
    }
    if (_writer.status != AVAssetWriterStatusWriting) return;
    if (_vIn.readyForMoreMediaData && [_vIn appendSampleBuffer:sb]) _last = pts;
}

- (void)appendAudio:(CMSampleBufferRef)sb {
    if (_finished || !_started || !_aIn || _writer.status != AVAssetWriterStatusWriting) return;
    CMTime pts = CMSampleBufferGetPresentationTimeStamp(sb);
    if (CMTimeCompare(pts, _start) < 0) return;
    if (_aIn.readyForMoreMediaData) [_aIn appendSampleBuffer:sb];
}

- (NSTimeInterval)duration {
    return _started ? CMTimeGetSeconds(CMTimeSubtract(_last, _start)) : 0;
}

- (void)finish:(void (^)(BOOL))done {
    if (_finished || !_started) { _finished = YES; [_writer cancelWriting]; if (done) done(NO); return; }
    _finished = YES;
    [_writer endSessionAtSourceTime:_last];
    [_vIn markAsFinished];
    [_aIn markAsFinished];
    AVAssetWriter *w = _writer;
    if ([w respondsToSelector:@selector(finishWritingWithCompletionHandler:)]) {
        [w finishWritingWithCompletionHandler:^{
            if (w.status != AVAssetWriterStatusCompleted) NSLog(@"MGVideoNoteWriter: %@", w.error);
            if (done) done(w.status == AVAssetWriterStatusCompleted);
        }];
    } else {
        // 10.8: только синхронный finishWriting
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            BOOL ok = ((BOOL (*)(id, SEL))objc_msgSend)(w, NSSelectorFromString(@"finishWriting"));
            if (done) done(ok);
        });
    }
}

@end

#pragma mark - Кольцо прогресса

@interface MGVideoNoteRing : NSView
@property (nonatomic) CGFloat progress;   // 0…1
@property (nonatomic) BOOL recording;
@end

@implementation MGVideoNoteRing
- (void)drawRect:(NSRect)dirty {
    NSRect r = NSInsetRect(self.bounds, 3, 3);
    NSBezierPath *track = [NSBezierPath bezierPathWithOvalInRect:r];
    track.lineWidth = 4;
    [[NSColor colorWithCalibratedWhite:0 alpha:0.12] setStroke];
    [track stroke];
    if (self.progress <= 0) return;
    NSPoint c = NSMakePoint(NSMidX(r), NSMidY(r));
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc appendBezierPathWithArcWithCenter:c radius:r.size.width / 2 startAngle:90
                                  endAngle:90 - 360 * MIN(1, self.progress) clockwise:YES];
    arc.lineWidth = 4;
    arc.lineCapStyle = NSRoundLineCapStyle;
    [(self.recording ? [NSColor colorWithCalibratedRed:0.92 green:0.23 blue:0.2 alpha:1]
                     : [NSColor colorWithCalibratedRed:0.2 green:0.5 blue:0.95 alpha:1]) setStroke];
    [arc stroke];
}
@end

#pragma mark - Recorder

typedef NS_ENUM(NSInteger, MGVNState) { MGVNIdle, MGVNRecording, MGVNDone };

@interface MGVideoNoteRecorder () <AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate>
@end

static MGVideoNoteRecorder *gRecorder;

@implementation MGVideoNoteRecorder {
    void (^_done)(NSString *, int, int, NSString *);
    AVCaptureSession *_session;
    AVCaptureVideoDataOutput *_vOut;
    AVCaptureAudioDataOutput *_aOut;
    dispatch_queue_t _q;
    MGVideoNoteWriter *_writer;       // трогается только на _q
    BOOL _hasAudio;
    MGVNState _state;
    NSView *_preview;
    MGVideoNoteRing *_ring;
    NSTextField *_time, *_hint;
    NSButton *_record, *_send, *_cancel;
    NSTimer *_timer;
    NSDate *_recStart;
    NSString *_path;
    NSTimeInterval _duration;
    BOOL _sendWhenDone, _closing;
}

+ (void)beginSheetForWindow:(NSWindow *)parent completion:(void (^)(NSString *, int, int, NSString *))done {
    if (gRecorder) return;
    gRecorder = [[MGVideoNoteRecorder alloc] init];
    gRecorder->_done = [done copy];
    [NSApp beginSheet:gRecorder.window modalForWindow:parent modalDelegate:gRecorder
       didEndSelector:@selector(sheetDidEnd:code:context:) contextInfo:NULL];
    [gRecorder startCamera];
}

- (id)init {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 340, 404)
                                              styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:YES];
    if ((self = [super initWithWindow:w])) [self buildUI];
    return self;
}

- (void)buildUI {
    NSView *v = self.window.contentView;
    v.wantsLayer = YES;

    NSTextField *title = [self label:MGL(@"Видеосообщение") font:[NSFont boldSystemFontOfSize:13] frame:NSMakeRect(20, 370, 300, 18)];
    title.alignment = NSCenterTextAlignment;
    [v addSubview:title];

    CGFloat side = 236;
    _ring = [[MGVideoNoteRing alloc] initWithFrame:NSMakeRect((340 - side - 16) / 2, 112, side + 16, side + 16)];
    [v addSubview:_ring];

    _preview = [[NSView alloc] initWithFrame:NSInsetRect(_ring.frame, 8, 8)];
    _preview.wantsLayer = YES;
    CGColorRef bg = CGColorCreateGenericGray(0.16, 1);
    _preview.layer.backgroundColor = bg;
    CGColorRelease(bg);
    _preview.layer.cornerRadius = side / 2;
    _preview.layer.masksToBounds = YES;
    [v addSubview:_preview positioned:NSWindowBelow relativeTo:_ring];

    _hint = [self label:@"" font:[NSFont systemFontOfSize:12]
                  frame:NSMakeRect(NSMinX(_preview.frame) + 30, NSMidY(_preview.frame) - 18, side - 60, 36)];
    _hint.alignment = NSCenterTextAlignment;
    _hint.textColor = [NSColor colorWithCalibratedWhite:0.85 alpha:1];
    _hint.hidden = YES;
    [v addSubview:_hint];

    _time = [self label:@"0:00 / 1:00" font:[NSFont systemFontOfSize:12] frame:NSMakeRect(20, 84, 300, 17)];
    _time.alignment = NSCenterTextAlignment;
    _time.textColor = [NSColor colorWithCalibratedWhite:0.35 alpha:1];
    [v addSubview:_time];

    _record = [self button:MGL(@"Запись") action:@selector(toggleRecord:) frame:NSMakeRect(120, 46, 100, 32)];
    _record.keyEquivalent = @" ";
    [v addSubview:_record];

    _cancel = [self button:MGL(@"Отмена") action:@selector(cancel:) frame:NSMakeRect(14, 10, 110, 32)];
    _cancel.keyEquivalent = @"\e";
    [v addSubview:_cancel];
    _send = [self button:MGL(@"Отправить") action:@selector(sendNote:) frame:NSMakeRect(216, 10, 110, 32)];
    _send.keyEquivalent = @"\r";
    _send.enabled = NO;
    [v addSubview:_send];
}

- (NSTextField *)label:(NSString *)s font:(NSFont *)f frame:(NSRect)r {
    NSTextField *l = [[NSTextField alloc] initWithFrame:r];
    l.bezeled = NO; l.drawsBackground = NO; l.editable = NO; l.selectable = NO;
    l.stringValue = s; l.font = f ?: [NSFont systemFontOfSize:12];
    [[l cell] setWraps:YES];
    return l;
}

- (NSButton *)button:(NSString *)t action:(SEL)a frame:(NSRect)r {
    NSButton *b = [[NSButton alloc] initWithFrame:r];
    b.bezelStyle = NSRoundedBezelStyle;
    b.title = t; b.target = self; b.action = a;
    return b;
}

#pragma mark Камера

- (void)showProblem:(NSString *)text {
    // Короткий текст — по центру круга (поле на две строки)
    NSRect f = _hint.frame;
    NSRect br = [text boundingRectWithSize:NSMakeSize(f.size.width - 4, 100) options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: _hint.font}];
    CGFloat h = ceil(br.size.height) + 2;
    _hint.frame = NSMakeRect(f.origin.x, NSMidY(_preview.frame) - h / 2, f.size.width, h);
    _hint.stringValue = text;
    _hint.hidden = NO;
    _record.enabled = NO;
}

- (void)startCamera {
    AVCaptureDevice *cam = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!cam) { [self showProblem:MGL(@"Камера не найдена")]; return; }
    NSError *err = nil;
    AVCaptureDeviceInput *vin = [AVCaptureDeviceInput deviceInputWithDevice:cam error:&err];
    if (!vin) { [self showProblem:err.localizedDescription ?: MGL(@"Не удалось включить камеру")]; return; }

    _q = dispatch_queue_create("mavegram.videonote", DISPATCH_QUEUE_SERIAL);
    _session = [AVCaptureSession new];
    [_session beginConfiguration];
    if ([_session canSetSessionPreset:AVCaptureSessionPreset640x480]) _session.sessionPreset = AVCaptureSessionPreset640x480;
    else _session.sessionPreset = AVCaptureSessionPresetMedium;
    if ([_session canAddInput:vin]) [_session addInput:vin];

    AVCaptureDevice *mic = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
    AVCaptureDeviceInput *ain = mic ? [AVCaptureDeviceInput deviceInputWithDevice:mic error:NULL] : nil;
    if (ain && [_session canAddInput:ain]) { [_session addInput:ain]; _hasAudio = YES; }

    _vOut = [AVCaptureVideoDataOutput new];
    _vOut.alwaysDiscardsLateVideoFrames = YES;
    _vOut.videoSettings = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)};
    [_vOut setSampleBufferDelegate:self queue:_q];
    if ([_session canAddOutput:_vOut]) [_session addOutput:_vOut];
    if (_hasAudio) {
        _aOut = [AVCaptureAudioDataOutput new];
        [_aOut setSampleBufferDelegate:self queue:_q];
        if ([_session canAddOutput:_aOut]) [_session addOutput:_aOut]; else _hasAudio = NO;
    }
    [_session commitConfiguration];

    AVCaptureVideoPreviewLayer *pl = [AVCaptureVideoPreviewLayer layerWithSession:_session];
    pl.videoGravity = AVLayerVideoGravityResizeAspectFill;
    pl.frame = _preview.layer.bounds;
    pl.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
    // Превью зеркальное, как в Photo Booth; записанное видео — нет (как в Telegram)
    AVCaptureConnection *pc = pl.connection;
    if ([pc isVideoMirroringSupported]) { pc.automaticallyAdjustsVideoMirroring = NO; pc.videoMirrored = YES; }
    [_preview.layer addSublayer:pl];

    [_session startRunning];
    if (!_hasAudio) _time.stringValue = MGL(@"0:00 / 1:00 — без звука (микрофон не найден)");
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sb fromConnection:(AVCaptureConnection *)c {
    if (!_writer) return;
    if (output == _vOut) [_writer appendVideo:sb];
    else [_writer appendAudio:sb];
}

#pragma mark Запись

- (NSString *)newPath {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"MaveGram"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"videonote-%@.mp4", [[NSUUID UUID] UUIDString]]];
}

- (void)toggleRecord:(id)sender {
    if (_state == MGVNRecording) [self stopRecording];
    else [self startRecording];
}

- (void)startRecording {
    if (!_session.isRunning) return;
    if (_path) [[NSFileManager defaultManager] removeItemAtPath:_path error:NULL];
    _path = [self newPath];
    MGVideoNoteWriter *w = [[MGVideoNoteWriter alloc] initWithPath:_path audio:_hasAudio];
    if (!w) { [self showProblem:MGL(@"Не удалось начать запись")]; return; }
    dispatch_sync(_q, ^{ self->_writer = w; });
    _state = MGVNRecording;
    _recStart = [NSDate date];
    _record.title = MGL(@"Стоп");
    _send.enabled = YES;
    _ring.recording = YES;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.05 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSModalPanelRunLoopMode];
}

- (void)tick:(NSTimer *)t {
    NSTimeInterval d = -[_recStart timeIntervalSinceNow];
    _ring.progress = d / MGVideoNoteMaxDuration;
    [_ring setNeedsDisplay:YES];
    _time.stringValue = [NSString stringWithFormat:@"%d:%02d / 1:00", (int)d / 60, (int)d % 60];
    if (d >= MGVideoNoteMaxDuration) [self stopRecording];
}

- (void)stopRecording {
    if (_state != MGVNRecording) return;
    [_timer invalidate]; _timer = nil;
    _state = MGVNDone;
    _record.title = MGL(@"Переснять");
    _record.enabled = NO;
    _send.enabled = NO;
    _ring.recording = NO;
    [_ring setNeedsDisplay:YES];
    __block MGVideoNoteWriter *w = nil;
    dispatch_sync(_q, ^{ w = self->_writer; self->_writer = nil; });
    [w finish:^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self writerFinished:w ok:ok]; });
    }];
}

- (void)writerFinished:(MGVideoNoteWriter *)w ok:(BOOL)ok {
    if (_closing) return;
    _duration = w.duration;
    _record.enabled = YES;
    if (!ok || _duration < 0.8) {
        _state = MGVNIdle;
        _record.title = MGL(@"Запись");
        _ring.progress = 0;
        [_ring setNeedsDisplay:YES];
        _time.stringValue = ok ? MGL(@"Слишком коротко — запишите ещё раз") : MGL(@"Ошибка записи — попробуйте ещё раз");
        _sendWhenDone = NO;
        return;
    }
    _send.enabled = YES;
    _time.stringValue = [NSString stringWithFormat:MGL(@"Записано %d:%02d"), (int)_duration / 60, (int)ceil(_duration) % 60];
    if (_sendWhenDone) [self sendNote:nil];
}

#pragma mark Кнопки

- (void)sendNote:(id)sender {
    if (_state == MGVNRecording) { _sendWhenDone = YES; [self stopRecording]; return; }
    if (_state != MGVNDone || !_path) return;
    NSString *thumb = [self makeThumbnail:_path];
    void (^done)(NSString *, int, int, NSString *) = _done;
    NSString *path = _path;
    int dur = MAX(1, (int)lround(_duration));
    _path = nil;   // файл отдаём TDLib — не удалять
    [self close:YES];
    if (done) done(path, dur, MGVideoNoteSide, thumb);
}

- (void)cancel:(id)sender {
    if (_state == MGVNRecording) {
        __block MGVideoNoteWriter *w = nil;
        dispatch_sync(_q, ^{ w = self->_writer; self->_writer = nil; });
        [w finish:nil];
    }
    if (_path) [[NSFileManager defaultManager] removeItemAtPath:_path error:NULL];
    [self close:NO];
}

- (void)close:(BOOL)sent {
    _closing = YES;
    [_timer invalidate]; _timer = nil;
    [_session stopRunning];
    [NSApp endSheet:self.window returnCode:sent];
}

- (void)sheetDidEnd:(NSWindow *)sheet code:(NSInteger)code context:(void *)ctx {
    [sheet orderOut:nil];
    gRecorder = nil;
}

// Обложка 160×160 JPEG — её показывают, пока видео не загрузилось
- (NSString *)makeThumbnail:(NSString *)path {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    AVAssetImageGenerator *g = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    g.maximumSize = CGSizeMake(160, 160);
    CGImageRef img = [g copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
    if (!img) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
    CGImageRelease(img);
    NSData *jpg = [rep representationUsingType:NSJPEGFileType properties:@{NSImageCompressionFactor: @0.8}];
    NSString *out = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"jpg"];
    return [jpg writeToFile:out atomically:YES] ? out : nil;
}

@end
