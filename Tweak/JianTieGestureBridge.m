#import "JianTieGestureBridge.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>
#import "JianTieLogger.h"

// Keyboard swipe-up entry, SpringBoard only.
//
// Registration route (V0.2.1): _UISystemGestureManager has no plain
// addGestureRecognizer:; the real interface captured on-device is
// addGestureRecognizer:toDisplayWithIdentity:. We hook that method,
// call the original first, and capture the exact manager + display
// identity SpringBoard itself registers with, then register our pan
// recognizer on the same pair. No guessed parameters. If capture
// never happens, fallbacks try the scene's display identity; if that
// fails too, the gesture entry simply stays off and Control Center
// keeps working.
@interface JTGestureBridge () <UIGestureRecognizerDelegate>
@property(nonatomic, copy) JTGestureTrigger trigger;
@property(nonatomic, strong) UIPanGestureRecognizer *recognizer;
@property(nonatomic, assign) CGPoint startPoint;
@property(nonatomic, strong) NSDate *startDate;
@property(nonatomic, assign) BOOL fired;
@property(nonatomic, assign) BOOL loggedIgnore;
@property(nonatomic, assign) BOOL keyboardVisibleAtStart;
@property(nonatomic, assign) BOOL installed;
@property(nonatomic, assign) BOOL installing;
@property(nonatomic, weak) id capturedManager;
@property(nonatomic, strong) id capturedIdentity;
@property(nonatomic, assign) BOOL keyboardNotificationVisible;
@property(nonatomic, strong) NSDate *lastKeyboardStateLog;
- (void)captureManager:(id)manager identity:(id)identity source:(NSString *)source;
- (void)tryInstallWithSource:(NSString *)source;
- (void)tryFallbackInstall;
- (BOOL)keyboardVisible;
@end

static JTGestureBridge *JTBridgeShared(void) {
    return [JTGestureBridge sharedBridge];
}

static IMP JTOrigAddGestureToDisplay = NULL;
static void JTAddGestureToDisplay(id self, SEL _cmd, id recognizer, id identity) {
    if (JTOrigAddGestureToDisplay) {
        ((void (*)(id, SEL, id, id))JTOrigAddGestureToDisplay)(self, _cmd, recognizer, identity);
    }
    if (recognizer != JTBridgeShared().recognizer) {
        [JTBridgeShared() captureManager:self identity:identity source:@"ui-hook"];
    }
}

static IMP JTOrigAddGestureEventToDisplay = NULL;
static void JTAddGestureEventToDisplay(id self, SEL _cmd, id recognizer, long long event, id identity) {
    if (JTOrigAddGestureEventToDisplay) {
        ((void (*)(id, SEL, id, long long, id))JTOrigAddGestureEventToDisplay)(self, _cmd, recognizer, event, identity);
    }
    if (recognizer != JTBridgeShared().recognizer) {
        [JTBridgeShared() captureManager:self identity:identity source:@"ui-hook-event"];
    }
}

// SpringBoard's own manager: capture the _UISystemGestureManager
// instance so the scene-identity fallback has a manager to register on.
static IMP JTOrigAddGestureWithType = NULL;
static void JTAddGestureWithType(id self, SEL _cmd, id recognizer, unsigned long long type) {
    if (JTOrigAddGestureWithType) {
        ((void (*)(id, SEL, id, unsigned long long))JTOrigAddGestureWithType)(self, _cmd, recognizer, type);
    }
    @try {
        id uiManager = [self valueForKey:@"systemGestureManager"];
        if (uiManager && !JTBridgeShared().capturedManager) {
            JTBridgeShared().capturedManager = uiManager;
            JTLog(@"gesture manager captured source=sb-hook class=%s",
                  NSStringFromClass([uiManager class]).UTF8String);
            dispatch_async(dispatch_get_main_queue(), ^{
                [JTBridgeShared() tryFallbackInstall];
            });
        }
    } @catch (NSException *exception) {
    }
}

@implementation JTGestureBridge

+ (instancetype)sharedBridge {
    static JTGestureBridge *bridge;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        bridge = [[self alloc] init];
    });
    return bridge;
}

- (UIPanGestureRecognizer *)makeRecognizer {
    UIPanGestureRecognizer *recognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    recognizer.minimumNumberOfTouches = 1;
    recognizer.maximumNumberOfTouches = 1;
    recognizer.cancelsTouchesInView = NO;
    recognizer.delaysTouchesBegan = NO;
    recognizer.delaysTouchesEnded = NO;
    recognizer.delegate = self;
    return recognizer;
}

- (void)captureManager:(id)manager identity:(id)identity source:(NSString *)source {
    if (self.installed || !manager || !identity) {
        return;
    }
    self.capturedManager = manager;
    self.capturedIdentity = identity;
    JTLog(@"gesture capture source=%s identity-class=%s", source.UTF8String,
          NSStringFromClass([identity class]).UTF8String);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self tryInstallWithSource:source];
    });
}

- (void)tryInstallWithSource:(NSString *)source {
    if (self.installed || self.installing || !self.capturedManager || !self.capturedIdentity) {
        return;
    }
    SEL selector = NSSelectorFromString(@"addGestureRecognizer:toDisplayWithIdentity:");
    if (![self.capturedManager respondsToSelector:selector]) {
        JTLog(@"gesture install no-selector source=%s", source.UTF8String);
        return;
    }
    self.installing = YES;
    @try {
        self.recognizer = [self makeRecognizer];
        ((void (*)(id, SEL, id, id))[self.capturedManager methodForSelector:selector])(
            self.capturedManager, selector, self.recognizer, self.capturedIdentity);
        self.installed = YES;
        JTLog(@"gesture bridge installed source=%s", source.UTF8String);
    } @catch (NSException *exception) {
        self.recognizer = nil;
        JTLog(@"gesture install failed source=%s", source.UTF8String);
    }
    self.installing = NO;
}

- (id)fallbackIdentity {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        for (NSString *key in @[@"displayIdentity", @"_displayIdentity"]) {
            @try {
                id identity = [scene valueForKey:key];
                if (identity) {
                    JTLog(@"gesture fallback identity source=scene key=%s class=%s",
                          key.UTF8String, NSStringFromClass([identity class]).UTF8String);
                    return identity;
                }
            } @catch (NSException *exception) {
            }
        }
    }
    Class identityClass = NSClassFromString(@"FBSDisplayIdentity");
    for (NSString *name in @[@"mainDisplayIdentity", @"mainIdentity", @"defaultDisplayIdentity"]) {
        SEL selector = NSSelectorFromString(name);
        if (identityClass && [identityClass respondsToSelector:selector]) {
            @try {
                id identity = ((id (*)(id, SEL))[identityClass methodForSelector:selector])(identityClass, selector);
                if (identity) {
                    JTLog(@"gesture fallback identity source=fbs sel=%s class=%s",
                          name.UTF8String, NSStringFromClass([identity class]).UTF8String);
                    return identity;
                }
            } @catch (NSException *exception) {
            }
        }
    }
    return nil;
}

- (void)tryFallbackInstall {
    if (self.installed || !self.capturedManager) {
        return;
    }
    if (!self.capturedIdentity) {
        self.capturedIdentity = [self fallbackIdentity];
    }
    [self tryInstallWithSource:@"fallback"];
}

- (void)installCaptureHooks {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class uiClass = NSClassFromString(@"_UISystemGestureManager");
        SEL addSelector = NSSelectorFromString(@"addGestureRecognizer:toDisplayWithIdentity:");
        if (uiClass && [uiClass instancesRespondToSelector:addSelector]) {
            Method method = class_getInstanceMethod(uiClass, addSelector);
            JTOrigAddGestureToDisplay = method_setImplementation(method, (IMP)JTAddGestureToDisplay);
            JTLog(@"gesture capture hook ui ok");
        } else {
            JTLog(@"gesture capture hook ui unavailable");
        }
        SEL eventSelector = NSSelectorFromString(@"addGestureRecognizer:recognitionEvent:toDisplayWithIdentity:");
        if (uiClass && [uiClass instancesRespondToSelector:eventSelector]) {
            Method method = class_getInstanceMethod(uiClass, eventSelector);
            JTOrigAddGestureEventToDisplay = method_setImplementation(method, (IMP)JTAddGestureEventToDisplay);
            JTLog(@"gesture capture hook ui-event ok");
        } else {
            JTLog(@"gesture capture hook ui-event unavailable");
        }
        Class sbClass = NSClassFromString(@"SBSystemGestureManager");
        SEL sbSelector = NSSelectorFromString(@"addGestureRecognizer:withType:");
        if (sbClass && [sbClass instancesRespondToSelector:sbSelector]) {
            Method method = class_getInstanceMethod(sbClass, sbSelector);
            JTOrigAddGestureWithType = method_setImplementation(method, (IMP)JTAddGestureWithType);
            JTLog(@"gesture capture hook sb ok");
        } else {
            JTLog(@"gesture capture hook sb unavailable");
        }
    });
}

- (void)startWithTrigger:(JTGestureTrigger)trigger {
    self.trigger = trigger;
    [self installCaptureHooks];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(keyboardWillShow:)
                   name:UIKeyboardWillShowNotification object:nil];
    [center addObserver:self selector:@selector(keyboardDidShow:)
                   name:UIKeyboardDidShowNotification object:nil];
    [center addObserver:self selector:@selector(keyboardWillHide:)
                   name:UIKeyboardWillHideNotification object:nil];
    [center addObserver:self selector:@selector(keyboardDidHide:)
                   name:UIKeyboardDidHideNotification object:nil];
    for (NSNumber *delay in @[@3, @8, @15, @30]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (!self.installed) {
                [self tryFallbackInstall];
                if (!self.installed) {
                    JTLog(@"gesture bridge not installed yet manager=%d identity=%d",
                          self.capturedManager ? 1 : 0, self.capturedIdentity ? 1 : 0);
                }
            }
        });
    }
}

- (void)keyboardWillShow:(NSNotification *)note {
    self.keyboardNotificationVisible = YES;
    JTLog(@"keyboard notification show");
}

- (void)keyboardDidShow:(NSNotification *)note {
    self.keyboardNotificationVisible = YES;
}

- (void)keyboardWillHide:(NSNotification *)note {
    self.keyboardNotificationVisible = NO;
    JTLog(@"keyboard notification hide");
}

- (void)keyboardDidHide:(NSNotification *)note {
    self.keyboardNotificationVisible = NO;
}

// V0.2.1 device log: recognizer registered and receiving touches,
// every swipe met the motion conditions, but the window-frame
// heuristic always reported kb=0 with the keyboard up. Detection is
// now notification flag OR window heuristic, the window state is
// logged (throttled) for diagnosis, and a strict fast swipe from
// deep in the keyboard zone fires even if detection still misses.
- (BOOL)keyboardVisible {
    if (self.keyboardNotificationVisible) {
        return YES;
    }
    CGFloat screenHeight = UIScreen.mainScreen.bounds.size.height;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        NSString *className = NSStringFromClass(window.class);
        if (![className containsString:@"Keyboard"]) {
            continue;
        }
        CGRect frame = window.frame;
        if (!window.hidden && window.alpha > 0.01 &&
            frame.size.height > 50.0 &&
            frame.origin.y < screenHeight - 50.0 &&
            frame.origin.y + frame.size.height > screenHeight - 50.0) {
            return YES;
        }
    }
    return NO;
}

- (void)logKeyboardWindowStates {
    if (self.lastKeyboardStateLog &&
        -self.lastKeyboardStateLog.timeIntervalSinceNow < 2.0) {
        return;
    }
    self.lastKeyboardStateLog = [NSDate date];
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        NSString *className = NSStringFromClass(window.class);
        if (![className containsString:@"Keyboard"] &&
            ![className containsString:@"TextEffects"]) {
            continue;
        }
        CGRect frame = window.frame;
        JTLog(@"kb window class=%s hidden=%d alpha=%.2f y=%.0f h=%.0f subviews=%lu",
              className.UTF8String, window.hidden ? 1 : 0, window.alpha,
              frame.origin.y, frame.size.height,
              (unsigned long)window.subviews.count);
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)recognizer {
    CGFloat height = UIScreen.mainScreen.bounds.size.height;
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        self.startPoint = [recognizer locationInView:nil];
        self.startDate = [NSDate date];
        self.fired = NO;
        self.loggedIgnore = NO;
        self.keyboardVisibleAtStart = [self keyboardVisible];
        if (self.startPoint.y > height * 0.55) {
            JTLog(@"gesture began y=%.0f kb=%d", self.startPoint.y,
                  self.keyboardVisibleAtStart ? 1 : 0);
            [self logKeyboardWindowStates];
        }
        return;
    }
    if (recognizer.state != UIGestureRecognizerStateChanged || self.fired ||
        !self.startDate || recognizer.numberOfTouches != 1) {
        return;
    }
    CGPoint point = [recognizer locationInView:nil];
    CGFloat deltaX = point.x - self.startPoint.x;
    CGFloat deltaY = point.y - self.startPoint.y;
    NSTimeInterval duration = -self.startDate.timeIntervalSinceNow;
    BOOL inKeyboardZone = self.startPoint.y > height * 0.58 &&
                          self.startPoint.y < height * 0.94;
    BOOL swipeUp = deltaY < -70.0 && fabs(deltaX) < 45.0 && duration < 0.55;
    if (!inKeyboardZone || !swipeUp) {
        return;
    }
    // V0.2.2 device log: UIKeyboard notifications in SpringBoard are
    // accurate (kb=1 exactly while the keyboard is up), while the
    // hosted keyboard window reports hidden=1 always. The strict-
    // swipe fallback from V0.2.2 caused false triggers with no
    // keyboard, so the gate is keyboard-visible only now.
    if (!self.keyboardVisibleAtStart) {
        if (!self.loggedIgnore) {
            self.loggedIgnore = YES;
            JTLog(@"gesture ignored no-keyboard");
        }
        return;
    }
    self.fired = YES;
    JTLog(@"gesture trigger");
    if (self.trigger) {
        self.trigger();
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

@end
