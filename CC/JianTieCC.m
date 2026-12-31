#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>

// ControlCenterUIKit is private on iOS. CCUIToggleModule is an NSObject
// subclass (per opa334's CCSupport module template); declare it locally.
@interface CCUIToggleModule : NSObject
@property(nonatomic, assign, getter=isSelected) BOOL selected;
- (UIImage *)iconGlyph;
- (UIColor *)selectedColor;
- (void)refreshState;
@end

@interface JianTieCCModule : CCUIToggleModule {
    BOOL _selected;
}
@end

@implementation JianTieCCModule

- (UIImage *)iconGlyph {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    UIImage *image = [UIImage imageNamed:@"glyph" inBundle:bundle
               compatibleWithTraitCollection:nil];
    if (image) {
        return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    return [UIImage systemImageNamed:@"doc.on.clipboard"];
}

- (UIColor *)selectedColor {
    return [UIColor systemBlueColor];
}

- (BOOL)isSelected {
    return _selected;
}

- (void)setSelected:(BOOL)selected {
    _selected = selected;
    [super refreshState];
    if (selected) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.jiong.jiantie.toggle"),
                                             NULL,
                                             NULL,
                                             true);
        // Momentary button: bounce back to unselected.
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_selected = NO;
            [super refreshState];
        });
    }
}

@end
