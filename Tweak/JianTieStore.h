#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface JTClipboardEntry : NSObject
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, assign) BOOL pinned;
- (instancetype)initWithText:(NSString *)text date:(NSDate *)date pinned:(BOOL)pinned;
@end

@interface JTClipboardStore : NSObject
+ (instancetype)sharedStore;
// Pinned entries first, then newest first within each group.
@property(nonatomic, readonly) NSArray<JTClipboardEntry *> *entries;
@property(nonatomic, readonly) NSUInteger pinnedCount;
- (void)recordText:(NSString *)text;
- (void)removeEntryAtIndex:(NSUInteger)index;
// Returns the new pinned state, or NO if the index was invalid.
- (BOOL)togglePinnedAtIndex:(NSUInteger)index;
// Removes every unpinned entry; pinned entries survive.
- (void)clear;
@end

NS_ASSUME_NONNULL_END
