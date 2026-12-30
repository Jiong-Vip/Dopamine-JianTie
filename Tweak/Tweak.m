#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <string.h>
#import "JianTieLogger.h"
#import "JianTieStore.h"
#import "JianTiePanel.h"
#import "JianTieGestureBridge.h"
#import "JianTiePasteHook.h"

static NSString * const JTDarwinToggleName = @"com.jiong.jiantie.toggle";

@interface JianTieApplication : NSObject
@property(nonatomic, strong) dispatch_source_t pollSource;
@property(nonatomic, assign) NSInteger lastChangeCount;
+ (instancetype)sharedApplication;
- (void)start;
@end

static void JTDarwinToggleCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    JianTieApplication *application = (__bridge JianTieApplication *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[JTPanelController sharedController] showOrToggleFromSource:@"cc"];
        (void)application;
    });
}

@implementation JianTieApplication

+ (instancetype)sharedApplication {
    static JianTieApplication *application;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        application = [[self alloc] init];
    });
    return application;
}

- (void)start {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        JTLog(@"JianTie startup");
        JTInstallPastePromptHook();
        self.lastChangeCount = UIPasteboard.generalPasteboard.changeCount;
        [[JTClipboardStore sharedStore] entries];
        dispatch_queue_t queue = dispatch_queue_create("com.jiong.jiantie.clipboard", DISPATCH_QUEUE_SERIAL);
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(source, dispatch_time(DISPATCH_TIME_NOW, 0), 700 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(source, ^{
            [self checkPasteboard];
        });
        dispatch_resume(source);
        self.pollSource = source;
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self,
                                        JTDarwinToggleCallback,
                                        (__bridge CFStringRef)JTDarwinToggleName,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        // Start immediately so capture hooks are in place before SpringBoard
        // registers its own system gestures.
        [[JTGestureBridge sharedBridge] startWithTrigger:^{
            JTPanelController *panel = [JTPanelController sharedController];
            if (!panel.isVisible) {
                [panel showOrToggleFromSource:@"gesture"];
            }
        }];
    });
}

- (void)checkPasteboard {
    UIPasteboard *pasteboard = UIPasteboard.generalPasteboard;
    NSInteger changeCount = pasteboard.changeCount;
    if (changeCount == self.lastChangeCount) {
        return;
    }
    self.lastChangeCount = changeCount;
    if (JTIsSelfPasteboardWrite(changeCount)) {
        JTLog(@"clipboard skip self-write change=%ld", (long)changeCount);
        return;
    }
    if (!pasteboard.hasStrings) {
        JTLog(@"clipboard skip no-string change=%ld", (long)changeCount);
        return;
    }
    JTLog(@"clipboard change=%ld reading", (long)changeCount);
    JTBeginPasteRead();
    NSString *string = pasteboard.string;
    JTEndPasteRead();
    JTLog(@"clipboard read done len=%lu", (unsigned long)string.length);
    if (string.length == 0 || [string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length == 0) {
        JTLog(@"clipboard skip empty change=%ld", (long)changeCount);
        return;
    }
    [[JTClipboardStore sharedStore] recordText:string];
}

@end

__attribute__((constructor)) static void JianTieInitialize(void) {
    // Raw marker first, before any ObjC runtime dependency beyond libc,
    // so a missing debug.log can be distinguished from a missing load.
    mkdir("/var/mobile/Library/JianTie", 0700);
    int fd = open("/var/mobile/Library/JianTie/ctor.marker", O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (fd >= 0) {
        const char *line = "ctor loaded\n";
        write(fd, line, strlen(line));
        close(fd);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [[JianTieApplication sharedApplication] start];
    });
}
