//
//  MGAuthWindowController.m
//

#import "MGAuthWindowController.h"
#import "MGStore.h"
#import "MGTDClient.h"
#import "MGUtil.h"

typedef enum {
    MGAuthStepLoading,
    MGAuthStepApi,
    MGAuthStepPhone,
    MGAuthStepCode,
    MGAuthStepPassword,
    MGAuthStepRegistration,
    MGAuthStepEmail,
    MGAuthStepEmailCode,
    MGAuthStepUnsupported,
} MGAuthStep;

@interface MGAuthWindowController () <NSWindowDelegate>
@end

@implementation MGAuthWindowController {
    MGAuthStep _step;
    NSDictionary *_state;
    BOOL _forcePhone;
    BOOL _busy;
    NSTextField *_title, *_info, *_error;
    NSTextField *_field1, *_field2;
    NSSecureTextField *_secure;
    NSButton *_next, *_alt, *_proxy;
    NSProgressIndicator *_spinner;
}

static NSTextField *MGLabel(NSRect frame, NSFont *font, NSColor *color, NSTextAlignment align) {
    NSTextField *l = [[NSTextField alloc] initWithFrame:frame];
    l.bezeled = NO; l.drawsBackground = NO; l.editable = NO; l.selectable = NO;
    l.font = font; l.textColor = color; l.alignment = align;
    [[l cell] setWraps:YES];
    [[l cell] setLineBreakMode:NSLineBreakByWordWrapping];
    return l;
}

- (id)init {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 440, 380)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                                                backing:NSBackingStoreBuffered defer:YES];
    w.title = MGL(@"MaveGram — вход");
    if ((self = [super initWithWindow:w])) {
        w.delegate = self;
        [self buildUI];
        [w center];
        _step = MGAuthStepLoading;
        [self applyStep];
    }
    return self;
}

- (void)buildUI {
    NSView *v = self.window.contentView;
    CGFloat W = v.bounds.size.width;

    // Логотип в духе OS X Lion: иконка и надпись хромом с отражением (scripts/make_wordmark.py)
    NSImage *logo = [NSImage imageNamed:@"LoginLogo"];
    if (logo) {
        NSSize ls = logo.size;
        NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(floor((W - ls.width) / 2), 282, ls.width, ls.height)];
        iv.image = logo;
        iv.imageScaling = NSImageScaleNone;
        [v addSubview:iv];
    } else {
        NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect((W - 72) / 2, 270, 72, 72)];
        icon.image = [NSApp applicationIconImage];
        [v addSubview:icon];
    }

    _title = MGLabel(NSMakeRect(20, 236, W - 40, 26), [NSFont boldSystemFontOfSize:17], [NSColor controlTextColor], NSCenterTextAlignment);
    _info = MGLabel(NSMakeRect(40, 186, W - 80, 46), [NSFont systemFontOfSize:12], [NSColor colorWithCalibratedWhite:0.35 alpha:1], NSCenterTextAlignment);
    [v addSubview:_title];
    [v addSubview:_info];

    _field1 = [[NSTextField alloc] initWithFrame:NSMakeRect((W - 260) / 2, 150, 260, 24)];
    _field2 = [[NSTextField alloc] initWithFrame:NSMakeRect((W - 260) / 2, 118, 260, 24)];
    _secure = [[NSSecureTextField alloc] initWithFrame:NSMakeRect((W - 260) / 2, 150, 260, 24)];
    for (NSTextField *f in @[_field1, _field2, _secure]) {
        f.font = [NSFont systemFontOfSize:14];
        [[f cell] setScrollable:YES];
        [[f cell] setUsesSingleLineMode:YES];
        f.target = self; f.action = @selector(next:);
        [v addSubview:f];
    }

    _error = MGLabel(NSMakeRect(30, 70, W - 60, 40), [NSFont systemFontOfSize:11],
                     [NSColor colorWithCalibratedRed:0.8 green:0.1 blue:0.1 alpha:1], NSCenterTextAlignment);
    [v addSubview:_error];

    _next = [[NSButton alloc] initWithFrame:NSMakeRect(W - 20 - 120, 14, 120, 32)];
    _next.bezelStyle = NSRoundedBezelStyle;
    _next.title = MGL(@"Далее");
    _next.keyEquivalent = @"\r";
    _next.target = self; _next.action = @selector(next:);
    [v addSubview:_next];

    _alt = [[NSButton alloc] initWithFrame:NSMakeRect((W - 220) / 2, 42, 220, 24)];
    _alt.bezelStyle = NSInlineBezelStyle;   // «ссылка» как в окнах Apple
    [_alt setButtonType:NSMomentaryPushInButton];
    _alt.font = [NSFont systemFontOfSize:11];
    _alt.target = self; _alt.action = @selector(alternate:);
    [v addSubview:_alt];

    _proxy = [[NSButton alloc] initWithFrame:NSMakeRect(14, 14, 110, 32)];
    _proxy.bezelStyle = NSRoundedBezelStyle;
    _proxy.title = MGL(@"Прокси…");
    _proxy.target = nil; _proxy.action = @selector(showPreferences:);   // по цепочке ответчиков до AppDelegate
    [v addSubview:_proxy];

    _spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(W - 20 - 120 - 26, 22, 16, 16)];
    _spinner.style = NSProgressIndicatorSpinningStyle;
    _spinner.controlSize = NSSmallControlSize;
    _spinner.displayedWhenStopped = NO;
    [v addSubview:_spinner];
}

#pragma mark - State

- (void)updateForAuthState:(NSDictionary *)state error:(NSString *)error {
    _state = state;
    NSString *t = MGType(state);
    MGAuthStep step = MGAuthStepLoading;
    if ([t isEqualToString:@"authorizationStateWaitTdlibParameters"]) {
        step = [[MGStore shared] hasApiCredentials] ? MGAuthStepLoading : MGAuthStepApi;
    } else if ([t isEqualToString:@"authorizationStateWaitPhoneNumber"]) step = MGAuthStepPhone;
    else if ([t isEqualToString:@"authorizationStateWaitCode"]) step = MGAuthStepCode;
    else if ([t isEqualToString:@"authorizationStateWaitPassword"]) step = MGAuthStepPassword;
    else if ([t isEqualToString:@"authorizationStateWaitRegistration"]) step = MGAuthStepRegistration;
    else if ([t isEqualToString:@"authorizationStateWaitEmailAddress"]) step = MGAuthStepEmail;
    else if ([t isEqualToString:@"authorizationStateWaitEmailCode"]) step = MGAuthStepEmailCode;
    else if ([t isEqualToString:@"authorizationStateWaitOtherDeviceConfirmation"] ||
             [t isEqualToString:@"authorizationStateWaitPremiumPurchase"]) step = MGAuthStepUnsupported;

    if (step != MGAuthStepPhone && step != MGAuthStepLoading && _forcePhone && step != MGAuthStepApi) step = MGAuthStepPhone;
    else if (step == MGAuthStepPhone) _forcePhone = NO;

    BOOL changed = (step != _step);
    _step = step;
    _busy = NO;
    if (changed) [self applyStep]; else [self refreshControls];
    _error.stringValue = error ?: @"";
}

- (NSString *)codeDescription {
    NSDictionary *info = MGDict(_state, @"code_info");
    NSDictionary *type = MGDict(info, @"type");
    NSString *tt = MGType(type);
    NSString *phone = MGStr(info, @"phone_number") ?: @"";
    if ([tt isEqualToString:@"authenticationCodeTypeTelegramMessage"])
        return MGL(@"Мы отправили код в приложение Telegram на другом вашем устройстве.");
    if ([tt hasPrefix:@"authenticationCodeTypeSms"])
        return [NSString stringWithFormat:MGL(@"Мы отправили SMS с кодом на номер +%@."), phone];
    if ([tt isEqualToString:@"authenticationCodeTypeCall"])
        return MGL(@"Вам позвонят и продиктуют код.");
    if ([tt isEqualToString:@"authenticationCodeTypeFlashCall"] || [tt isEqualToString:@"authenticationCodeTypeMissedCall"])
        return MGL(@"Вам поступит звонок. Введите последние цифры номера, с которого звонили.");
    if ([tt isEqualToString:@"authenticationCodeTypeFragment"])
        return MGL(@"Код отправлен в анонимный номер на fragment.com.");
    return MGL(@"Введите код подтверждения.");
}

- (void)applyStep {
    _field1.stringValue = @""; _field2.stringValue = @""; _secure.stringValue = @"";
    _field1.hidden = YES; _field2.hidden = YES; _secure.hidden = YES; _alt.hidden = YES;
    _next.hidden = NO;
    _next.title = MGL(@"Далее");
    NSTextField *focus = nil;

    switch (_step) {
        case MGAuthStepLoading:
            _title.stringValue = MGL(@"Подключение…");
            _info.stringValue = @"";
            _next.hidden = YES;
            break;
        case MGAuthStepApi:
            _title.stringValue = MGL(@"Ключи API");
            _info.stringValue = MGL(@"Получите api_id и api_hash на my.telegram.org (раздел API development tools). Их нужно ввести один раз.");
            _field1.hidden = NO; _field2.hidden = NO;
            [[_field1 cell] setPlaceholderString:MGL(@"api_id (число)")];
            [[_field2 cell] setPlaceholderString:@"api_hash"];
            focus = _field1;
            break;
        case MGAuthStepPhone:
            _title.stringValue = MGL(@"Ваш номер телефона");
            _info.stringValue = MGL(@"Введите номер в международном формате, вместе с кодом страны.");
            _field1.hidden = NO;
            [[_field1 cell] setPlaceholderString:@"+7 900 000-00-00"];
            focus = _field1;
            break;
        case MGAuthStepCode: {
            _title.stringValue = MGL(@"Код подтверждения");
            _info.stringValue = [self codeDescription];
            _field1.hidden = NO;
            [[_field1 cell] setPlaceholderString:MGL(@"Код")];
            _alt.hidden = NO;
            BOOL canResend = MGDict(MGDict(_state, @"code_info"), @"next_type") != nil;
            _alt.title = canResend ? MGL(@"Отправить код другим способом") : MGL(@"Изменить номер");
            focus = _field1;
            break;
        }
        case MGAuthStepPassword: {
            _title.stringValue = MGL(@"Облачный пароль");
            NSString *hint = MGStr(_state, @"password_hint");
            _info.stringValue = hint.length ? [NSString stringWithFormat:MGL(@"Включена двухэтапная проверка. Подсказка: %@"), hint]
                                            : MGL(@"Включена двухэтапная проверка. Введите облачный пароль.");
            _secure.hidden = NO;
            [[_secure cell] setPlaceholderString:MGL(@"Пароль")];
            _alt.hidden = NO; _alt.title = MGL(@"Изменить номер");
            focus = _secure;
            break;
        }
        case MGAuthStepRegistration:
            _title.stringValue = MGL(@"Регистрация");
            _info.stringValue = MGL(@"Этот номер ещё не зарегистрирован. Введите имя, чтобы создать аккаунт.");
            _field1.hidden = NO; _field2.hidden = NO;
            [[_field1 cell] setPlaceholderString:MGL(@"Имя")];
            [[_field2 cell] setPlaceholderString:MGL(@"Фамилия (необязательно)")];
            focus = _field1;
            break;
        case MGAuthStepEmail:
            _title.stringValue = MGL(@"Адрес эл. почты");
            _info.stringValue = MGL(@"Telegram просит привязать почту для входа.");
            _field1.hidden = NO;
            [[_field1 cell] setPlaceholderString:@"name@example.com"];
            focus = _field1;
            break;
        case MGAuthStepEmailCode:
            _title.stringValue = MGL(@"Код из письма");
            _info.stringValue = MGL(@"Мы отправили код на вашу почту.");
            _field1.hidden = NO;
            [[_field1 cell] setPlaceholderString:MGL(@"Код")];
            focus = _field1;
            break;
        case MGAuthStepUnsupported:
            _title.stringValue = MGL(@"Нужно другое устройство");
            _info.stringValue = MGL(@"Этот способ входа пока не поддерживается. Войдите по номеру телефона.");
            _alt.hidden = NO; _alt.title = MGL(@"Войти по номеру");
            _next.hidden = YES;
            break;
    }
    [self refreshControls];
    if (focus) [self.window makeFirstResponder:focus];
}

- (void)refreshControls {
    BOOL loading = (_step == MGAuthStepLoading) || _busy;
    if (loading) [_spinner startAnimation:nil]; else [_spinner stopAnimation:nil];
    _next.enabled = !_busy;
}

#pragma mark - Actions

- (void)send:(NSDictionary *)q {
    _busy = YES;
    _error.stringValue = @"";
    [self refreshControls];
    [[MGTDClient shared] send:q handler:^(NSDictionary *r) {
        if (!MGIsError(r)) return;   // успех придёт новым состоянием авторизации
        self->_busy = NO;
        [self refreshControls];
        [self showError:r];
    }];
}

- (void)showError:(NSDictionary *)r {
    NSString *m = MGStr(r, @"message") ?: MGL(@"Ошибка");
    NSDictionary *known = @{
        @"PHONE_NUMBER_INVALID": MGL(@"Неверный номер телефона."),
        @"PHONE_NUMBER_BANNED": MGL(@"Этот номер заблокирован в Telegram."),
        @"PHONE_CODE_INVALID": MGL(@"Неверный код."),
        @"PHONE_CODE_EXPIRED": MGL(@"Код устарел, запросите новый."),
        @"PASSWORD_HASH_INVALID": MGL(@"Неверный пароль."),
        @"FIRSTNAME_INVALID": MGL(@"Недопустимое имя."),
        @"EMAIL_INVALID": MGL(@"Неверный адрес почты."),
        @"CODE_INVALID": MGL(@"Неверный код."),
        @"UPDATE_APP_TO_LOGIN": MGL(@"Сервер требует обновить TDLib. Пересоберите libtdjson из свежих исходников."),
    };
    if ([m isEqualToString:@"API_ID_INVALID"] || [m isEqualToString:@"API_ID_PUBLISHED_FLOOD"]) {
        _error.stringValue = MGL(@"api_id/api_hash не подошли. Введите их заново.");
        [[MGStore shared] resetApiCredentialsAndRestart];
        return;
    }
    NSString *text = [known objectForKey:m];
    if (!text && [m hasPrefix:@"Too Many Requests: retry after "]) {
        int s = [[m substringFromIndex:31] intValue];
        text = [NSString stringWithFormat:MGL(@"Слишком много попыток. Повторите через %@."), MGFormatDuration(s)];
    }
    _error.stringValue = text ?: m;
}

- (NSString *)trimmed:(NSTextField *)f {
    return [f.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)next:(id)sender {
    if (_busy) return;
    switch (_step) {
        case MGAuthStepApi: {
            NSInteger apiId = [[self trimmed:_field1] integerValue];
            NSString *hash = [self trimmed:_field2];
            if (apiId <= 0 || hash.length < 16) { _error.stringValue = MGL(@"Проверьте api_id и api_hash."); return; }
            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            [d setInteger:apiId forKey:MGDefaultsApiId];
            [d setObject:hash forKey:MGDefaultsApiHash];
            [d synchronize];
            _step = MGAuthStepLoading;
            [self applyStep];
            [[MGStore shared] sendTdlibParameters];
            break;
        }
        case MGAuthStepPhone: {
            NSString *raw = [self trimmed:_field1];
            NSMutableString *digits = [NSMutableString string];
            for (NSUInteger i = 0; i < raw.length; i++) {
                unichar c = [raw characterAtIndex:i];
                if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c];
            }
            if (digits.length < 7) { _error.stringValue = MGL(@"Введите номер полностью."); return; }
            _forcePhone = NO;
            [self send:@{@"@type": @"setAuthenticationPhoneNumber", @"phone_number": digits}];
            break;
        }
        case MGAuthStepCode: {
            NSString *code = [self trimmed:_field1];
            if (!code.length) return;
            [self send:@{@"@type": @"checkAuthenticationCode", @"code": code}];
            break;
        }
        case MGAuthStepPassword:
            if (!_secure.stringValue.length) return;
            [self send:@{@"@type": @"checkAuthenticationPassword", @"password": _secure.stringValue}];
            break;
        case MGAuthStepRegistration: {
            NSString *first = [self trimmed:_field1];
            if (!first.length) { _error.stringValue = MGL(@"Введите имя."); return; }
            [self send:@{@"@type": @"registerUser", @"first_name": first, @"last_name": [self trimmed:_field2],
                         @"disable_notification": @NO}];
            break;
        }
        case MGAuthStepEmail:
            [self send:@{@"@type": @"setAuthenticationEmailAddress", @"email_address": [self trimmed:_field1]}];
            break;
        case MGAuthStepEmailCode:
            [self send:@{@"@type": @"checkAuthenticationEmailCode",
                         @"code": @{@"@type": @"emailAddressAuthenticationCode", @"code": [self trimmed:_field1]}}];
            break;
        default:
            break;
    }
}

- (void)alternate:(id)sender {
    if (_step == MGAuthStepCode && MGDict(MGDict(_state, @"code_info"), @"next_type")) {
        [self send:@{@"@type": @"resendAuthenticationCode", @"reason": @{@"@type": @"resendCodeReasonUserRequest"}}];
        return;
    }
    // «Изменить номер»: TDLib разрешает setAuthenticationPhoneNumber из этих состояний
    _forcePhone = YES;
    _step = MGAuthStepPhone;
    [self applyStep];
}

- (void)windowWillClose:(NSNotification *)n {
    // Без входа приложению делать нечего
    if (![[MGStore shared].authStateType isEqualToString:@"authorizationStateReady"]) [NSApp terminate:nil];
}

@end
