#import "JianTieGestureBridge.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>
#import "JianTieLogger.h"

@interface JTGestureBridge () <UIGestureRecognizerDelegate>
@property(nonatomic, copy) JTGestureTrigger trigger;
@property(nonatomic, strong) UIPanGestureRecognizer *recognizer;
@property(nonatomic, assign) CGPoint startPoint;
@property(nonatomic, strong) NSDate *startDate;
@property(nonatomic, assign) BOOL fired;
@property(nonatomic, assign) BOOL installed;
- (void)tryInstallOnManager:(id)manager source:(NSString *)source;
- (void)tryInstallFallbacks;
@end

static JTGestureBridge *JTBridgeShared(void) {
    return [JTGestureBridge sharedBridge];
}

// Capture the live _UISystemGestureManager when SpringBoard registers its
// own system gestures, then attach our recognizer to the same manager.
static IMP JTOrigAddGestureWithType = NULL;
static void JTAddGestureWithType(id self, SEL _cmd, id recognizer, unsigned long long type) {
    if (JTOrigAddGestureWithType) {
        ((void (*)(id, SEL, id, unsigned long long))JTOrigAddGestureWithType)(self, _cmd, recognizer, type);
    }
    @try {
        id uiManager = [self valueForKey:@"systemGestureManager"];
        if (uiManager) {
            [JTBridgeShared() tryInstallOnManager:uiManager source:@"sb-capture"];
        }
    } @catch (NSException *exception) {
    }
}

static IMP JTOrigAddGestureRecognitionEvent = NULL;
static void JTAddGestureRecognitionEvent(id self, SEL _cmd, id recognizer, long long event) {
    if (JTOrigAddGestureRecognitionEvent) {
        ((void (*)(id, SEL, id, long long))JTOrigAddGestureRecognitionEvent)(self, _cmd, recognizer, event);
    }
    [JTBridgeShared() tryInstallOnManager:self source:@"ui-capture"];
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
    recognizer.delegate = self;
    return recognizer;
}

- (void)tryInstallOnManager:(id)manager source:(NSString *)source {
    if (self.installed || !manager) {
        return;
    }
    SEL selector = @selector(addGestureRecognizer:);
    if (![manager respondsToSelector:selector]) {
        JTLog(@"gesture manager no addGestureRecognizer source=%s class=%s", source.UTF8String, NSStringFromClass([manager class]).UTF8String);
        SEL eventSelector = NSSelectorFromString(@"addGestureRecognizer:recognitionEvent:");
        if ([manager respondsToSelector:eventSelector]) {
            @try {
                self.recognizer = [self makeRecognizer];
                ((void (*)(id, SEL, id, long long))[manager methodForSelector:eventSelector])(manager, eventSelector, self.recognizer, 0);
                self.installed = YES;
                JTLog(@"gesture bridge installed via recognitionEvent source=%s", source.UTF8String);
            } @catch (NSException *exception) {
                self.recognizer = nil;
                JTLog(@"gesture recognitionEvent install failed");
            }
        }
        return;
    }
    @try {
        self.recognizer = [self makeRecognizer];
        ((void (*)(id, SEL, id))[manager methodForSelector:selector])(manager, selector, self.recognizer);
        self.installed = YES;
        JTLog(@"gesture bridge installed source=%s", source.UTF8String);
    } @catch (NSException *exception) {
        self.recognizer = nil;
        JTLog(@"gesture install failed source=%s", source.UTF8String);
    }
}

- (void)installCaptureHooks {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class sbClass = NSClassFromString(@"SBSystemGestureManager");
        SEL sbSelector = NSSelectorFromString(@"addGestureRecognizer:withType:");
        if (sbClass && [sbClass instancesRespondToSelector:sbSelector]) {
            Method method = class_getInstanceMethod(sbClass, sbSelector);
            JTOrigAddGestureWithType = method_setImplementation(method, (IMP)JTAddGestureWithType);
            JTLog(@"gesture capture hook sb ok");
        } else {
            JTLog(@"gesture capture hook sb unavailable");
        }
        Class uiClass = NSClassFromString(@"__UISystemGestureManager") ?: NSClassFromString(@"_UISystemGestureManager");
        SEL uiSelector = NSSelectorFromString(@"addGestureRecognizer:recognitionEvent:");
        if (uiClass && [uiClass instancesRespondToSelector:uiSelector]) {
            Method method = class_getInstanceMethod(uiClass, uiSelector);
            JTOrigAddGestureRecognitionEvent = method_setImplementation(method, (IMP)JTAddGestureRecognitionEvent);
            JTLog(@"gesture capture hook ui ok");
        } else {
            JTLog(@"gesture capture hook ui unavailable");
        }
    });
}

- (void)tryInstallFallbacks {
    if (self.installed) {
        return;
    }
    // Scene context route.
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        for (NSString *key in @[@"context", @"_context"]) {
            @try {
                id context = [scene valueForKey:key];
                id sbManager = [context valueForKey:@"systemGestureManager"];
                id uiManager = [sbManager valueForKey:@"systemGestureManager"];
                [self tryInstallOnManager:uiManager source:@"scene-context"];
                if (self.installed) {
                    return;
                }
            } @catch (NSException *exception) {
            }
        }
    }
    // System gesture window route.
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if ([NSStringFromClass(window.class) containsString:@"SystemGesture"]) {
            @try {
                self.recognizer = [self makeRecognizer];
                [window addGestureRecognizer:self.recognizer];
                self.installed = YES;
                JTLog(@"gesture bridge installed source=window class=%s", NSStringFromClass(window.class).UTF8String);
                return;
            } @catch (NSException *exception) {
                JTLog(@"gesture window install failed");
            }
        }
    }
    JTLog(@"gesture bridge not installed yet windows=%lu", (unsigned long)UIApplication.sharedApplication.windows.count);
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        JTLog(@"gesture window candidate class=%s level=%.0f", NSStringFromClass(window.class).UTF8String, window.windowLevel);
    }
}

- (void)startWithTrigger:(JTGestureTrigger)trigger {
    self.trigger = trigger;
    [self installCaptureHooks];
    [self tryInstallFallbacks];
    // Retry for a while: scene/manager may appear after we load.
    for (NSNumber *delay in @[@3, @8, @15, @30]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self tryInstallFallbacks];
        });
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        self.startPoint = [recognizer locationInView:nil];
        self.startDate = [NSDate date];
        self.fired = NO;
        return;
    }
    if (recognizer.state != UIGestureRecognizerStateChanged || self.fired || !self.startDate || recognizer.numberOfTouches != 1) {
        return;
    }
    CGPoint point = [recognizer locationInView:nil];
    CGFloat height = UIScreen.mainScreen.bounds.size.height;
    CGFloat deltaX = point.x - self.startPoint.x;
    CGFloat deltaY = point.y - self.startPoint.y;
    NSTimeInterval duration = -self.startDate.timeIntervalSinceNow;
    if (self.startPoint.y > height * 0.55 && deltaY < -80.0 && fabs(deltaX) < 50.0 && duration < 0.6) {
        self.fired = YES;
        JTLog(@"gesture trigger");
        if (self.trigger) {
            self.trigger();
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

@end
