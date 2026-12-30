//
//  main.m — MaveGram: неофициальный клиент Telegram для OS X 10.8 Mountain Lion и 10.9 Mavericks.
//

#import <Cocoa/Cocoa.h>
#import "MGAppDelegate.h"

static MGAppDelegate *gDelegate;   // NSApp.delegate — слабая ссылка, держим сами

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        gDelegate = [MGAppDelegate new];
        app.delegate = gDelegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
    return 0;
}
