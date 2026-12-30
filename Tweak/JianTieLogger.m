#import "JianTieLogger.h"
#import <os/lock.h>

static NSString * const JTDirectory = @"/var/mobile/Library/JianTie";
static NSString * const JTLogFile = @"/var/mobile/Library/JianTie/debug.log";
static const unsigned long long JTLogLimit = 256ULL * 1024ULL;

NSString *JTDataDirectory(void) {
    return JTDirectory;
}

static void JTEnsureDirectory(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDirectory = NO;
    if (![fm fileExistsAtPath:JTDirectory isDirectory:&isDirectory] || !isDirectory) {
        NSError *error = nil;
        [fm createDirectoryAtPath:JTDirectory
       withIntermediateDirectories:YES
                        attributes:@{ NSFilePosixPermissions: @0700 }
                             error:&error];
        if (error) {
            return;
        }
    }
    [fm setAttributes:@{ NSFilePosixPermissions: @0700 } ofItemAtPath:JTDirectory error:NULL];
}

void JTLog(NSString *format, ...) {
    // Called from the poll queue, main queue and hook contexts.
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    @autoreleasepool {
        JTEnsureDirectory();
        va_list args;
        va_start(args, format);
        NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
        va_end(args);
        if (message.length == 0) {
            return;
        }

        NSFileManager *fm = [NSFileManager defaultManager];
        NSDictionary *attributes = [fm attributesOfItemAtPath:JTLogFile error:NULL];
        NSNumber *size = attributes[NSFileSize];
        if (size.unsignedLongLongValue >= JTLogLimit) {
            NSString *rotated = [JTLogFile stringByAppendingString:@".1"];
            [fm removeItemAtPath:rotated error:NULL];
            [fm moveItemAtPath:JTLogFile toPath:rotated error:NULL];
        }

        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], message];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (![fm fileExistsAtPath:JTLogFile]) {
            [fm createFileAtPath:JTLogFile contents:data attributes:@{ NSFilePosixPermissions: @0600 }];
        } else {
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:JTLogFile];
            if (handle) {
                [handle seekToEndOfFile];
                [handle writeData:data];
                [handle closeFile];
                [fm setAttributes:@{ NSFilePosixPermissions: @0600 } ofItemAtPath:JTLogFile error:NULL];
            }
        }
    }
    os_unfair_lock_unlock(&lock);
}
