#import "JianTiePanel.h"
#import "JianTieStore.h"
#import "JianTieLogger.h"
#import "JianTiePasteHook.h"

@interface JTPanelViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (void)reloadData;
@property(nonatomic, weak) JTPanelController *owner;
@property(nonatomic, strong) UIControl *outsideControl;
@property(nonatomic, strong) UIView *sheet;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UILabel *emptyLabel;
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, strong) UIButton *clearButton;
@property(nonatomic, strong) UIButton *closeButton;
@property(nonatomic, strong) UIButton *logButton;
@property(nonatomic, assign) NSInteger suppressSelectionRow;
@property(nonatomic, strong) NSDate *suppressSelectionUntil;
- (void)copyEntryAtIndex:(NSUInteger)index autoPaste:(BOOL)autoPaste;
@end

@interface JTPanelController ()
@property(nonatomic, strong) UIWindow *window;
@property(nonatomic, strong) JTPanelViewController *viewController;
@property(nonatomic, weak) UIWindow *previousKeyWindow;
@property(nonatomic, readwrite, getter=isVisible) BOOL visible;
@end

@implementation JTPanelController

+ (instancetype)sharedController {
    static JTPanelController *controller;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controller = [[self alloc] init];
    });
    return controller;
}

- (UIWindowScene *)activeWindowScene {
    UIWindowScene *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) {
            return windowScene;
        }
        if (!fallback) {
            fallback = windowScene;
        }
    }
    return fallback;
}

- (void)createWindowIfNeeded {
    if (self.window) {
        return;
    }
    UIWindowScene *scene = [self activeWindowScene];
    if (!scene) {
        JTLog(@"panel error no active window scene");
        return;
    }
    self.window = [[UIWindow alloc] initWithWindowScene:scene];
    self.window.windowLevel = UIWindowLevelAlert + 10000.0;
    self.window.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = [[JTPanelViewController alloc] init];
    self.viewController = (JTPanelViewController *)self.window.rootViewController;
    self.viewController.owner = self;
}

- (void)showOrToggleFromSource:(NSString *)source {
    NSAssert(NSThread.isMainThread, @"panel must run on main thread");
    if (self.visible) {
        [self close];
        JTLog([source isEqualToString:@"cc"] ? @"panel close source=cc" : @"panel close source=gesture");
        return;
    }
    if ([source isEqualToString:@"cc"]) {
        [self attemptCloseControlCenter];
    }
    [self createWindowIfNeeded];
    if (!self.window) {
        return;
    }
    self.visible = YES;
    self.previousKeyWindow = nil;
    for (UIWindow *candidate in self.window.windowScene.windows) {
        if (candidate != self.window && candidate.isKeyWindow) {
            self.previousKeyWindow = candidate;
            break;
        }
    }
    [self.viewController reloadData];
    self.window.hidden = NO;
    [self.window makeKeyAndVisible];
    JTLog([source isEqualToString:@"cc"] ? @"panel open source=cc" : @"panel open source=gesture");
}

- (void)close {
    if (!self.visible) {
        return;
    }
    self.visible = NO;
    self.window.hidden = YES;
    [self.previousKeyWindow makeKeyWindow];
    self.previousKeyWindow = nil;
    JTLog(@"panel close");
}

- (void)attemptCloseControlCenter {
    @try {
        Class controllerClass = NSClassFromString(@"SBControlCenterController");
        if (!controllerClass) {
            JTLog(@"cc close unavailable class");
            return;
        }
        id controller = nil;
        NSArray<NSString *> *factories = @[@"sharedInstance", @"sharedController", @"defaultController"];
        for (NSString *name in factories) {
            SEL selector = NSSelectorFromString(name);
            if ([controllerClass respondsToSelector:selector]) {
                controller = ((id (*)(id, SEL))[controllerClass methodForSelector:selector])(controllerClass, selector);
                if (controller) {
                    break;
                }
            }
        }
        if (!controller) {
            JTLog(@"cc close unavailable instance");
            return;
        }
        NSArray<NSString *> *closeSelectors = @[@"dismissAnimated:", @"dismiss", @"closeControlCenter", @"_dismissAnimated:"];
        for (NSString *name in closeSelectors) {
            SEL selector = NSSelectorFromString(name);
            if (![controller respondsToSelector:selector]) {
                continue;
            }
            if ([name hasSuffix:@":"]) {
                void (*sendBool)(id, SEL, BOOL) = (void (*)(id, SEL, BOOL))[controller methodForSelector:selector];
                sendBool(controller, selector, YES);
            } else {
                void (*sendVoid)(id, SEL) = (void (*)(id, SEL))[controller methodForSelector:selector];
                sendVoid(controller, selector);
            }
            JTLog(@"cc close attempted");
            return;
        }
        JTLog(@"cc close unavailable method");
    } @catch (NSException *exception) {
        JTLog(@"cc close failed");
    }
}

@end

@implementation JTPanelViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    self.outsideControl = [UIControl new];
    self.outsideControl.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.28];
    [self.outsideControl addTarget:self action:@selector(outsideTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.outsideControl];

    self.sheet = [UIView new];
    self.sheet.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    self.sheet.layer.cornerRadius = 18.0;
    self.sheet.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    self.sheet.clipsToBounds = YES;
    [self.view addSubview:self.sheet];

    self.titleLabel = [UILabel new];
    self.titleLabel.textColor = UIColor.whiteColor;
    self.titleLabel.font = [UIFont boldSystemFontOfSize:20.0];
    [self.sheet addSubview:self.titleLabel];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeButton setTitle:@"关闭" forState:UIControlStateNormal];
    self.closeButton.tintColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    [self.closeButton addTarget:self action:@selector(closeTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.sheet addSubview:self.closeButton];

    self.clearButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.clearButton setTitle:@"清空" forState:UIControlStateNormal];
    self.clearButton.tintColor = [UIColor systemRedColor];
    [self.clearButton addTarget:self action:@selector(clearTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.sheet addSubview:self.clearButton];

    self.logButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.logButton setTitle:@"复制日志" forState:UIControlStateNormal];
    self.logButton.titleLabel.font = [UIFont systemFontOfSize:12.0];
    self.logButton.tintColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    [self.logButton addTarget:self action:@selector(logTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.sheet addSubview:self.logButton];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 66.0;
    self.tableView.tableFooterView = [UIView new];
    [self.sheet addSubview:self.tableView];

    self.emptyLabel = [UILabel new];
    self.emptyLabel.text = @"暂无记录，复制一段文字试试";
    self.emptyLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    self.tableView.backgroundView = self.emptyLabel;

    self.suppressSelectionRow = -1;
    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(entryLongPressed:)];
    longPress.minimumPressDuration = 0.5;
    [self.tableView addGestureRecognizer:longPress];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat sheetHeight = MAX(300.0, height * 0.55);
    self.outsideControl.frame = self.view.bounds;
    self.sheet.frame = CGRectMake(0.0, height - sheetHeight, width, sheetHeight);
    self.titleLabel.frame = CGRectMake(18.0, 12.0, width - 220.0, 34.0);
    self.closeButton.frame = CGRectMake(width - 68.0, 8.0, 60.0, 40.0);
    self.clearButton.frame = CGRectMake(width - 132.0, 8.0, 60.0, 40.0);
    self.logButton.frame = CGRectMake(18.0, 47.0, 75.0, 24.0);
    self.tableView.frame = CGRectMake(0.0, 74.0, width, sheetHeight - 74.0);
}

- (void)reloadData {
    NSUInteger count = JTClipboardStore.sharedStore.entries.count;
    self.titleLabel.text = [NSString stringWithFormat:@"简贴  ·  %lu", (unsigned long)count];
    self.emptyLabel.hidden = count != 0;
    self.clearButton.enabled = count != 0;
    [self.tableView reloadData];
}

- (void)outsideTapped:(id)sender {
    [self.owner close];
}

- (void)closeTapped:(id)sender {
    [self.owner close];
}

- (void)clearTapped:(id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空历史？"
                                                                   message:@"所有简贴记录都会删除。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        [JTClipboardStore.sharedStore clear];
        [self reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)logTapped:(id)sender {
    NSString *path = [JTDataDirectory() stringByAppendingPathComponent:@"debug.log"];
    NSString *logText = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (logText.length > 0) {
        UIPasteboard.generalPasteboard.string = logText;
        JTNoteSelfPasteboardWrite(UIPasteboard.generalPasteboard.changeCount);
        JTLog(@"diagnostic log copied len=%lu", (unsigned long)logText.length);
        [self.owner close];
    } else {
        JTLog(@"diagnostic log copy skipped empty");
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return JTClipboardStore.sharedStore.entries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"JianTieEntryCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.backgroundColor = UIColor.clearColor;
        cell.textLabel.textColor = UIColor.whiteColor;
        cell.textLabel.font = [UIFont systemFontOfSize:16.0];
        cell.textLabel.numberOfLines = 2;
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11.0];
    }
    JTClipboardEntry *entry = JTClipboardStore.sharedStore.entries[indexPath.row];
    NSArray<NSString *> *lines = [entry.text componentsSeparatedByString:@"\n"];
    NSUInteger lineCount = MIN(lines.count, 2U);
    cell.textLabel.text = [[lines subarrayWithRange:NSMakeRange(0, lineCount)] componentsJoinedByString:@"\n"];
    cell.detailTextLabel.text = [self relativeTime:entry.date];
    return cell;
}

- (NSString *)relativeTime:(NSDate *)date {
    NSTimeInterval seconds = -date.timeIntervalSinceNow;
    if (seconds < 60.0) {
        return @"刚刚";
    }
    if (seconds < 3600.0) {
        return [NSString stringWithFormat:@"%lu 分钟前", (unsigned long)(seconds / 60.0)];
    }
    if (seconds < 86400.0) {
        return [NSString stringWithFormat:@"%lu 小时前", (unsigned long)(seconds / 3600.0)];
    }
    return [NSString stringWithFormat:@"%lu 天前", (unsigned long)(seconds / 86400.0)];
}

- (void)copyEntryAtIndex:(NSUInteger)index autoPaste:(BOOL)autoPaste {
    NSArray<JTClipboardEntry *> *entries = JTClipboardStore.sharedStore.entries;
    if (index >= entries.count) {
        return;
    }
    NSString *entryText = entries[index].text;
    // Move the chosen entry to the top ourselves; the poller skips
    // reading back our own pasteboard write.
    [JTClipboardStore.sharedStore recordText:entryText];
    UIPasteboard.generalPasteboard.string = entryText;
    JTNoteSelfPasteboardWrite(UIPasteboard.generalPasteboard.changeCount);
    [self.owner close];
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [feedback prepare];
    [feedback impactOccurred];
    JTLog(@"entry copied len=%lu auto=%d", (unsigned long)entryText.length, autoPaste ? 1 : 0);
    if (autoPaste) {
        // Give focus a moment to return to the frontmost app's text
        // field before sending Cmd+V. If nothing is focused the
        // keystroke is a no-op and manual paste still works.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            JTSendPasteKeystroke();
        });
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.suppressSelectionRow == indexPath.row &&
        self.suppressSelectionUntil &&
        [self.suppressSelectionUntil timeIntervalSinceNow] > 0) {
        self.suppressSelectionRow = -1;
        self.suppressSelectionUntil = nil;
        return;
    }
    [self copyEntryAtIndex:(NSUInteger)indexPath.row autoPaste:YES];
}

// Long press = copy only, no auto-input (escape hatch).
- (void)entryLongPressed:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }
    CGPoint point = [recognizer locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath) {
        return;
    }
    self.suppressSelectionRow = indexPath.row;
    self.suppressSelectionUntil = [NSDate dateWithTimeIntervalSinceNow:1.0];
    [self copyEntryAtIndex:(NSUInteger)indexPath.row autoPaste:NO];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        [JTClipboardStore.sharedStore removeEntryAtIndex:indexPath.row];
        [self reloadData];
    }
}

@end
