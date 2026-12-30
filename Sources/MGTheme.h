//
//  MGTheme.h — скеоморфные темы оформления: палитры, фактуры, глянец, тиснёный текст,
//  векторные иконки и самодельные кнопки. Всё рисуется кодом, без картинок:
//  работает на Retina и почти не занимает память.
//
//  Встроенные темы: Аметист, Ночь, Сумерки, День, Аква. Переключаются на лету
//  (MGThemeChangedNotification), выбор хранится в NSUserDefaults.
//

#import <Cocoa/Cocoa.h>

extern NSString *const MGThemeChangedNotification;

NSArray  *MGThemeNames(void);
NSInteger MGThemeIndex(void);
void      MGThemeSetIndex(NSInteger index);
BOOL      MGThemeIsDark(void);

// --- Цвета текущей темы ---
NSColor *MGThemeWindow(void);          // фон окна / рамка
NSColor *MGThemeSidebar(void);         // панель папок (с фактурой)
NSColor *MGThemeList(void);            // список чатов (с фактурой)
NSColor *MGThemeChatBackground(void);  // фон ленты (с фактурой)
NSColor *MGThemeAccent(void);
NSColor *MGThemeAccentLight(void);
NSColor *MGThemeText(void);
NSColor *MGThemeTextSecondary(void);
NSColor *MGThemeLink(void);
NSColor *MGThemeSeparator(void);
NSColor *MGThemeBubble(BOOL outgoing, BOOL top);   // верх/низ градиента «пузыря»
NSColor *MGThemeBubbleStroke(BOOL outgoing);
NSColor *MGThemeBubbleText(BOOL outgoing);
NSColor *MGThemeBubbleDim(BOOL outgoing);          // время, подписи
NSColor *MGThemeSidebarText(void);
NSColor *MGThemeShadowColor(void);                 // тень тиснёного текста

// Роли текста в сообщениях (цвет подставляется при отрисовке — темы меняются на лету)
extern NSString *const MGTextRoleAttribute;   // значение: @"body" / @"dim" / @"accent"
NSAttributedString *MGThemeApplyRoles(NSAttributedString *s, BOOL outgoing);

// --- Примитивы ---
void MGThemeGloss(NSBezierPath *path, NSColor *top, NSColor *bottom, CGFloat glossAlpha);
void MGThemeInnerShadow(NSBezierPath *path, CGFloat blur, CGFloat alpha);
void MGThemeInset(NSRect rect, CGFloat radius);                 // «вдавленное» поле
void MGThemeEmbossedText(NSString *s, NSRect rect, NSDictionary *attrs);
void MGThemeBadge(NSRect rect, NSString *text, BOOL muted, BOOL onAccent);
CGFloat MGThemeBadgeWidth(NSString *text);
void MGThemeBevelLine(NSRect rect, BOOL vertical);               // тёмная + светлая линия
void MGThemeBarBackground(NSRect rect, BOOL flippedTop);         // глянцевая панель
void MGThemeSelection(NSRect rect);                              // выделенная строка
void MGThemePill(NSRect rect);                                   // плашка даты / сервиса

// --- Иконки ---
typedef enum {
    MGGlyphChats,
    MGGlyphPerson,
    MGGlyphGroup,
    MGGlyphChannel,
    MGGlyphUnread,
    MGGlyphGear,
    MGGlyphSearch,
    MGGlyphClip,
    MGGlyphSmile,
    MGGlyphSend,
    MGGlyphPalette,
} MGGlyph;
void MGThemeDrawGlyph(MGGlyph g, NSRect rect, NSColor *color);

typedef enum {
    MGGlyphButtonFlat,     // иконка, подсветка при нажатии
    MGGlyphButtonRound,    // глянцевый кружок цвета акцента
} MGGlyphButtonStyle;

@interface MGGlyphButton : NSView
@property (nonatomic) MGGlyph glyph;
@property (nonatomic) MGGlyphButtonStyle style;
@property (nonatomic, unsafe_unretained) id target;
@property (nonatomic) SEL action;
+ (MGGlyphButton *)buttonWithGlyph:(MGGlyph)g style:(MGGlyphButtonStyle)s frame:(NSRect)f target:(id)t action:(SEL)a;
@end

// Полоса заголовка в цвет темы поверх стандартной (под кнопками «светофора»)
@interface MGTitleBarView : NSView
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *status;
+ (MGTitleBarView *)installInWindow:(NSWindow *)window;
@end

// Панель, залитая цветом-блоком (перерисовывается при смене темы)
@interface MGTexturedView : NSView
@property (nonatomic, copy) NSColor *(^fillBlock)(void);
@property (nonatomic) BOOL bevelRight;
@property (nonatomic) BOOL bevelTop;
@end

#pragma mark - Стандартные элементы Aqua (не зависят от темы)

// Серая панель как у нижней/верхней полосы окон 10.8–10.9 (Mail, Finder)
void MGAquaBar(NSRect rect, BOOL active, BOOL lineTop, BOOL lineBottom);
// Белый закруглённый «колодец» поля ввода, как в «Сообщениях»
void MGAquaField(NSRect rect, CGFloat radius, BOOL focused);
// Счётчик-капсула в стиле боковых панелей Mail/Finder
CGFloat MGAquaBadgeWidth(NSString *text);
void MGAquaBadge(NSRect rect, NSString *text, BOOL muted, BOOL selected);
// Системная иконка OS X (CoreTypes.bundle или иконка приложения), nil — если нет
NSImage *MGSystemIcon(NSString *name);
