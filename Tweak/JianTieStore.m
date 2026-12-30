#import "JianTieStore.h"
#import "JianTieLogger.h"

static NSString * const JTHistoryPath = @"/var/mobile/Library/JianTie/history.json";
static const NSUInteger JTMaximumEntries = 50;
static const NSUInteger JTMaximumTextLength = 10000;
static NSString * const JTTruncationMarker = @"\n…(已截断)";

@implementation JTClipboardEntry

- (instancetype)initWithText:(NSString *)text date:(NSDate *)date pinned:(BOOL)pinned isPrivate:(BOOL)isPrivate {
    self = [super init];
    if (self) {
        _text = [text copy];
        _date = date;
        _pinned = pinned;
        _isPrivate = isPrivate;
    }
    return self;
}

@end

@interface JTClipboardStore ()
@property(nonatomic, strong) NSMutableArray<JTClipboardEntry *> *mutableEntries;
- (void)save;
- (void)sortEntries;
- (void)trimToLimit;
@end

@implementation JTClipboardStore

+ (instancetype)sharedStore {
    static JTClipboardStore *store;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        store = [[self alloc] initPrivate];
    });
    return store;
}

- (instancetype)init {
    return [self initPrivate];
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _mutableEntries = [NSMutableArray array];
        [self load];
    }
    return self;
}

// The poller records on a background queue while the panel reads and
// mutates on the main queue; every public entry point takes the lock.
- (NSArray<JTClipboardEntry *> *)entries {
    @synchronized (self) {
        return [self.mutableEntries copy];
    }
}

- (NSUInteger)pinnedCount {
    @synchronized (self) {
        NSUInteger count = 0;
        for (JTClipboardEntry *entry in self.mutableEntries) {
            if (entry.pinned) {
                count++;
            }
        }
        return count;
    }
}

// Pinned first; newest first inside each group. Stable for equal dates.
- (void)sortEntries {
    [self.mutableEntries sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(JTClipboardEntry *a, JTClipboardEntry *b) {
        if (a.pinned != b.pinned) {
            return a.pinned ? NSOrderedAscending : NSOrderedDescending;
        }
        return [b.date compare:a.date];
    }];
}

// Cap total entries, evicting oldest unpinned first. Pinned entries
// are never evicted; if everything is pinned the cap is exceeded.
- (void)trimToLimit {
    while (self.mutableEntries.count > JTMaximumEntries) {
        NSInteger victim = -1;
        for (NSInteger i = (NSInteger)self.mutableEntries.count - 1; i >= 0; i--) {
            if (!self.mutableEntries[(NSUInteger)i].pinned) {
                victim = i;
                break;
            }
        }
        if (victim < 0) {
            break;
        }
        [self.mutableEntries removeObjectAtIndex:(NSUInteger)victim];
    }
}

- (void)load {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:JTDataDirectory()
  withIntermediateDirectories:YES
                   attributes:@{ NSFilePosixPermissions: @0700 }
                        error:NULL];
    [fm setAttributes:@{ NSFilePosixPermissions: @0700 } ofItemAtPath:JTDataDirectory() error:NULL];

    NSData *data = [NSData dataWithContentsOfFile:JTHistoryPath options:0 error:NULL];
    if (!data) {
        return;
    }

    NSError *error = nil;
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
    BOOL valid = [object isKindOfClass:[NSArray class]];
    if (valid) {
        for (id item in (NSArray *)object) {
            if (![item isKindOfClass:[NSDictionary class]]) {
                valid = NO;
                break;
            }
            id text = item[@"text"];
            id timestamp = item[@"ts"];
            id pin = item[@"pin"];
            id priv = item[@"priv"];
            if (![text isKindOfClass:[NSString class]] || ![timestamp isKindOfClass:[NSNumber class]] ||
                (pin && ![pin isKindOfClass:[NSNumber class]]) ||
                (priv && ![priv isKindOfClass:[NSNumber class]])) {
                valid = NO;
                break;
            }
        }
    }

    if (!valid || error) {
        NSString *badPath = [JTHistoryPath stringByAppendingString:@".bad"];
        [fm removeItemAtPath:badPath error:NULL];
        if (![fm moveItemAtPath:JTHistoryPath toPath:badPath error:NULL]) {
            [fm copyItemAtPath:JTHistoryPath toPath:badPath error:NULL];
        }
        [fm setAttributes:@{ NSFilePosixPermissions: @0600 } ofItemAtPath:badPath error:NULL];
        JTLog(@"history load error, rebuilt empty table");
        [self save];
        return;
    }

    for (NSDictionary *item in (NSArray *)object) {
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:[item[@"ts"] doubleValue]];
        BOOL pinned = [item[@"pin"] boolValue];
        BOOL isPrivate = [item[@"priv"] boolValue];
        [self.mutableEntries addObject:[[JTClipboardEntry alloc] initWithText:item[@"text"] date:date pinned:pinned isPrivate:isPrivate]];
    }
    [self sortEntries];
    [self trimToLimit];
}

- (void)recordText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]]) {
        return;
    }
    @synchronized (self) {
        [self recordTextLocked:text];
    }
}

- (void)recordTextLocked:(NSString *)text {
    NSString *storedText = text;
    BOOL truncated = NO;
    if (storedText.length > JTMaximumTextLength) {
        NSUInteger prefixLength = JTMaximumTextLength > JTTruncationMarker.length ? JTMaximumTextLength - JTTruncationMarker.length : 0;
        storedText = [storedText substringToIndex:prefixLength];
        truncated = YES;
    }
    if (truncated) {
        storedText = [storedText stringByAppendingString:JTTruncationMarker];
    }

    NSUInteger duplicateIndex = NSNotFound;
    for (NSUInteger index = 0; index < self.mutableEntries.count; index++) {
        if ([self.mutableEntries[index].text isEqualToString:storedText]) {
            duplicateIndex = index;
            break;
        }
    }
    BOOL wasPinned = NO;
    BOOL wasPrivate = NO;
    if (duplicateIndex != NSNotFound) {
        // Re-copying a pinned/private entry keeps both states.
        wasPinned = self.mutableEntries[duplicateIndex].pinned;
        wasPrivate = self.mutableEntries[duplicateIndex].isPrivate;
        [self.mutableEntries removeObjectAtIndex:duplicateIndex];
    }
    [self.mutableEntries insertObject:[[JTClipboardEntry alloc] initWithText:storedText date:[NSDate date] pinned:wasPinned isPrivate:wasPrivate] atIndex:0];
    [self sortEntries];
    [self trimToLimit];
    JTLog(truncated ? @"record event len=%lu truncated=1" : @"record event len=%lu truncated=0", (unsigned long)text.length);
    [self save];
}

- (void)removeEntryAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= self.mutableEntries.count) {
            return;
        }
        [self.mutableEntries removeObjectAtIndex:index];
        JTLog(@"delete event");
        [self save];
    }
}

- (BOOL)togglePinnedAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= self.mutableEntries.count) {
            return NO;
        }
        JTClipboardEntry *entry = self.mutableEntries[index];
        entry.pinned = !entry.pinned;
        [self sortEntries];
        JTLog(@"pin event pinned=%d", entry.pinned ? 1 : 0);
        [self save];
        return entry.pinned;
    }
}

- (BOOL)togglePrivateAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= self.mutableEntries.count) {
            return NO;
        }
        JTClipboardEntry *entry = self.mutableEntries[index];
        entry.isPrivate = !entry.isPrivate;
        JTLog(@"private event private=%d", entry.isPrivate ? 1 : 0);
        [self save];
        return entry.isPrivate;
    }
}

- (void)clear {
    @synchronized (self) {
        [self clearLocked];
    }
}

- (void)clearLocked {
    NSMutableArray<JTClipboardEntry *> *kept = [NSMutableArray array];
    for (JTClipboardEntry *entry in self.mutableEntries) {
        if (entry.pinned) {
            [kept addObject:entry];
        }
    }
    self.mutableEntries = kept;
    JTLog(@"clear event kept-pinned=%lu", (unsigned long)kept.count);
    [self save];
}

- (void)save {
    NSMutableArray *array = [NSMutableArray arrayWithCapacity:self.mutableEntries.count];
    for (JTClipboardEntry *entry in self.mutableEntries) {
        [array addObject:@{ @"text": entry.text, @"ts": @([entry.date timeIntervalSince1970]), @"pin": @(entry.pinned), @"priv": @(entry.isPrivate) }];
    }
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:&error];
    if (!data || error) {
        JTLog(@"history serialization error");
        return;
    }
    [NSFileManager.defaultManager createDirectoryAtPath:JTDataDirectory()
                             withIntermediateDirectories:YES
                                              attributes:@{ NSFilePosixPermissions: @0700 }
                                                   error:NULL];
    BOOL written = [data writeToFile:JTHistoryPath options:NSDataWritingAtomic error:&error];
    if (!written || error) {
        JTLog(@"history write error");
        return;
    }
    [NSFileManager.defaultManager setAttributes:@{ NSFilePosixPermissions: @0600 } ofItemAtPath:JTHistoryPath error:NULL];
}

@end
