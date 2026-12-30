#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^JTGestureTrigger)(void);

@interface JTGestureBridge : NSObject
+ (instancetype)sharedBridge;
- (void)startWithTrigger:(JTGestureTrigger)trigger;
@end

NS_ASSUME_NONNULL_END
