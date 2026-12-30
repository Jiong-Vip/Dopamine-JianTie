#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface JTClipboardEntry : NSObject
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, assign) BOOL pinned;
// Display mask only: the real text is unchanged and stays usable.
@property(nonatomic, assign) BOOL isPrivate;
- (instancetype)initWithText:(NSString *)text date:(NSDate *)date pinned:(BOOL)pinned isPrivate:(BOOL)isPrivate;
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
// Returns the new private state, or NO if the index was invalid.
- (BOOL)togglePrivateAtIndex:(NSUInteger)index;
// Removes every unpinned entry; pinned entries survive.
- (void)clear;
@end

NS_ASSUME_NONNULL_END
