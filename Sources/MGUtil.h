//
//  MGUtil.h — мелкие помощники: безопасный доступ к JSON TDLib, форматирование дат,
//  цвета и бюджет памяти. Всё совместимо с OS X 10.8 SDK (без nullability/generics).
//

#import <Cocoa/Cocoa.h>

// --- Безопасный доступ к словарям из JSON (NSNull -> nil, int64 строкой -> число) ---
NSString     *MGStr(NSDictionary *d, NSString *key);
long long     MGLong(NSDictionary *d, NSString *key);
int           MGInt(NSDictionary *d, NSString *key);
double        MGDouble(NSDictionary *d, NSString *key);
BOOL          MGBool(NSDictionary *d, NSString *key);
NSDictionary *MGDict(NSDictionary *d, NSString *key);
NSArray      *MGArray(NSDictionary *d, NSString *key);
NSString     *MGType(NSDictionary *d);

// --- Перевод: ключ — русский текст, перевод в Resources/<язык>.lproj/Localizable.strings ---
#define MGL(s) [[NSBundle mainBundle] localizedStringForKey:(s) value:nil table:nil]

// --- Форматирование ---
NSString *MGFormatListDate(int unixTime);      // «12:34», «Пн», «12.03.14»
NSString *MGFormatTime(int unixTime);          // «12:34»
NSString *MGFormatDay(int unixTime);           // «Сегодня», «Вчера», «3 марта»
NSString *MGFormatDuration(int seconds);       // «1:05»
NSString *MGFormatBytes(long long bytes);      // «1,2 МБ»
BOOL      MGSameDay(int a, int b);

// --- Внешний вид ---
NSColor  *MGPeerColor(long long peerId);
NSString *MGInitials(NSString *title);
NSImage  *MGAvatarImage(NSImage *photo, NSString *title, long long peerId, CGFloat side);
void      MGDrawAvatar(NSRect rect, NSImage *photo, NSString *title, long long peerId);

// --- Ресурсы машины ---
unsigned long long MGPhysicalMemory(void);
BOOL               MGIsLowMemoryMac(void);   // <= 2 ГБ
NSUInteger         MGImageCacheBudget(void); // байт под декодированные картинки
NSString          *MGHardwareModel(void);

// --- Пути ---
NSString *MGAppSupportDir(void);
NSString *MGCachesDir(void);

// Без -[NSArray firstObject] (публичный только с 10.9 SDK)
static inline id MGFirst(NSArray *a) { return a.count ? [a objectAtIndex:0] : nil; }
