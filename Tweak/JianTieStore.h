#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface JTClipboardEntry : NSObject
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) NSDate *date;
- (instancetype)initWithText:(NSString *)text date:(NSDate *)date;
@end

@interface JTClipboardStore : NSObject
+ (instancetype)sharedStore;
@property(nonatomic, readonly) NSArray<JTClipboardEntry *> *entries;
- (void)recordText:(NSString *)text;
- (void)removeEntryAtIndex:(NSUInteger)index;
- (void)clear;
@end

NS_ASSUME_NONNULL_END
