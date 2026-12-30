#import "JianTieStore.h"
#import "JianTieLogger.h"

static NSString * const JTHistoryPath = @"/var/mobile/Library/JianTie/history.json";
static const NSUInteger JTMaximumEntries = 50;
static const NSUInteger JTMaximumTextLength = 10000;
static NSString * const JTTruncationMarker = @"\n…(已截断)";

@implementation JTClipboardEntry

- (instancetype)initWithText:(NSString *)text date:(NSDate *)date {
    self = [super init];
    if (self) {
        _text = [text copy];
        _date = date;
    }
    return self;
}

@end

@interface JTClipboardStore ()
@property(nonatomic, strong) NSMutableArray<JTClipboardEntry *> *mutableEntries;
- (void)save;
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

- (NSArray<JTClipboardEntry *> *)entries {
    return [self.mutableEntries copy];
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
            if (![text isKindOfClass:[NSString class]] || ![timestamp isKindOfClass:[NSNumber class]]) {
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
        if (self.mutableEntries.count >= JTMaximumEntries) {
            break;
        }
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:[item[@"ts"] doubleValue]];
        [self.mutableEntries addObject:[[JTClipboardEntry alloc] initWithText:item[@"text"] date:date]];
    }
}

- (void)recordText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]]) {
        return;
    }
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
    if (duplicateIndex != NSNotFound) {
        [self.mutableEntries removeObjectAtIndex:duplicateIndex];
    }
    [self.mutableEntries insertObject:[[JTClipboardEntry alloc] initWithText:storedText date:[NSDate date]] atIndex:0];
    while (self.mutableEntries.count > JTMaximumEntries) {
        [self.mutableEntries removeLastObject];
    }
    JTLog(truncated ? @"record event len=%lu truncated=1" : @"record event len=%lu truncated=0", (unsigned long)text.length);
    [self save];
}

- (void)removeEntryAtIndex:(NSUInteger)index {
    if (index >= self.mutableEntries.count) {
        return;
    }
    [self.mutableEntries removeObjectAtIndex:index];
    JTLog(@"delete event");
    [self save];
}

- (void)clear {
    [self.mutableEntries removeAllObjects];
    JTLog(@"clear event");
    [self save];
}

- (void)save {
    NSMutableArray *array = [NSMutableArray arrayWithCapacity:self.mutableEntries.count];
    for (JTClipboardEntry *entry in self.mutableEntries) {
        [array addObject:@{ @"text": entry.text, @"ts": @([entry.date timeIntervalSince1970]) }];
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
