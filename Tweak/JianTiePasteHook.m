// Paste-prompt suppression adapted from NoPasteAlerts16 (MIT, 0xkuj):
// https://github.com/0xkuj/NoPasteAlerts16
// Scoped to JianTie's own reads: only the first "pasted" alert raised
// while JTBeginPasteRead/JTEndPasteRead bracket a read (and within a
// short deadline) is auto-allowed. Every other alert goes through the
// original implementation unchanged.
#import "JianTiePasteHook.h"
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import "JianTieLogger.h"

static volatile BOOL JTPasteReadActive = NO;
static volatile BOOL JTPasteAutoAllowConsumed = NO;
static volatile CFAbsoluteTime JTPasteReadDeadline = 0;
static volatile NSInteger JTSelfWriteChangeCount = -1;

void JTBeginPasteRead(void) {
    JTPasteAutoAllowConsumed = NO;
    JTPasteReadDeadline = CFAbsoluteTimeGetCurrent() + 10.0;
    JTPasteReadActive = YES;
}

void JTEndPasteRead(void) {
    JTPasteReadActive = NO;
}

void JTNoteSelfPasteboardWrite(NSInteger changeCount) {
    JTSelfWriteChangeCount = changeCount;
}

BOOL JTIsSelfPasteboardWrite(NSInteger changeCount) {
    // Exact match only: changeCount can reset (observed change=0 in
    // device logs), and a <= test would then swallow real copies
    // until the counter climbs past the stale value.
    return JTSelfWriteChangeCount >= 0 && changeCount == JTSelfWriteChangeCount;
}

static IMP JTOrigActivateAlertItem = NULL;
static void JTActivateAlertItem(id self, SEL _cmd, id alertItem) {
    if (JTPasteReadActive && !JTPasteAutoAllowConsumed &&
        CFAbsoluteTimeGetCurrent() < JTPasteReadDeadline) {
        Class alertClass = NSClassFromString(@"SBUserNotificationAlert");
        if (alertClass && [alertItem isKindOfClass:alertClass]) {
            Ivar ivar = class_getInstanceVariable(alertClass, "_alertSource");
            id source = ivar ? object_getIvar(alertItem, ivar) : nil;
            if ([source isKindOfClass:[NSString class]] &&
                [source isEqualToString:@"pasted"]) {
                SEL setActivated = NSSelectorFromString(@"_setActivated:");
                SEL sendResponse = NSSelectorFromString(@"_sendResponseAndCleanUp:");
                if ([alertItem respondsToSelector:setActivated] &&
                    [alertItem respondsToSelector:sendResponse]) {
                    JTPasteAutoAllowConsumed = YES;
                    ((void (*)(id, SEL, BOOL))[alertItem methodForSelector:setActivated])(alertItem, setActivated, NO);
                    ((void (*)(id, SEL, BOOL))[alertItem methodForSelector:sendResponse])(alertItem, sendResponse, YES);
                    JTLog(@"paste prompt auto-allowed");
                    return;
                }
            }
        }
    }
    if (JTOrigActivateAlertItem) {
        ((void (*)(id, SEL, id))JTOrigActivateAlertItem)(self, _cmd, alertItem);
    }
}

void JTInstallPastePromptHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = NSClassFromString(@"SBAlertItem");
        SEL selector = NSSelectorFromString(@"activateAlertItem:");
        if (cls && [cls respondsToSelector:selector]) {
            Method method = class_getClassMethod(cls, selector);
            JTOrigActivateAlertItem = method_setImplementation(method, (IMP)JTActivateAlertItem);
            JTLog(@"paste prompt hook ok");
        } else {
            JTLog(@"paste prompt hook unavailable");
        }
    });
}

typedef void *IOHIDEventRef;
typedef void *IOHIDEventSystemClientRef;
void JTSendPasteKeystroke(void) {
    void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!iokit) { JTLog(@"hid paste no iokit"); return; }
    IOHIDEventSystemClientRef (*createClient)(CFAllocatorRef) =
        dlsym(iokit, "IOHIDEventSystemClientCreate");
    IOHIDEventRef (*createKeyboard)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t) =
        dlsym(iokit, "IOHIDEventCreateKeyboardEvent");
    void (*dispatchEvent)(IOHIDEventSystemClientRef, IOHIDEventRef) =
        dlsym(iokit, "IOHIDEventSystemClientDispatchEvent");
    if (!createClient || !createKeyboard || !dispatchEvent) {
        JTLog(@"hid paste symbols missing");
        return;
    }
    IOHIDEventSystemClientRef client = createClient(kCFAllocatorDefault);
    if (!client) { JTLog(@"hid paste no client"); return; }
    // usage page 7 (keyboard), 0xE3 = Left GUI (Command), 0x19 = V
    struct { uint32_t usage; Boolean down; } sequence[] = {
        {0xE3, true}, {0x19, true}, {0x19, false}, {0xE3, false},
    };
    for (int i = 0; i < 4; i++) {
        uint64_t timestamp = mach_absolute_time();
        IOHIDEventRef event = createKeyboard(kCFAllocatorDefault, timestamp, 7,
                                             sequence[i].usage, sequence[i].down, 0);
        if (event) {
            dispatchEvent(client, event);
            CFRelease(event);
        }
    }
    CFRelease(client);
    JTLog(@"hid paste sent");
}
