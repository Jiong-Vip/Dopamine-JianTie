#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface JTPanelController : NSObject
+ (instancetype)sharedController;
@property(nonatomic, readonly, getter=isVisible) BOOL visible;
- (void)showOrToggleFromSource:(NSString *)source;
- (void)close;
@end

NS_ASSUME_NONNULL_END
