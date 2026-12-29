// The Trash, as Finder uses it: every disk has its own, and "Put Back" works.
#import <Foundation/Foundation.h>

#include <errno.h>

// Returns 0, or an `errno` that says why not. Any thread may call this.
uint32_t torrentile_trash_put(const uint8_t *path, uint64_t len) {
    @autoreleasepool {
        NSString *text = [[NSString alloc] initWithBytes:path length:len encoding:NSUTF8StringEncoding];
        if (text.length == 0) return ENOENT;
        NSError *error = nil;
        if ([NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:text] resultingItemURL:nil error:&error]) return 0;
        NSError *cause = error.userInfo[NSUnderlyingErrorKey];
        if ([cause.domain isEqualToString:NSPOSIXErrorDomain] && cause.code > 0) return (uint32_t)cause.code;
        if (![error.domain isEqualToString:NSCocoaErrorDomain]) return EIO;
        switch (error.code) {
            case NSFileNoSuchFileError:
            case NSFileReadNoSuchFileError:
                return ENOENT;
            case NSFileWriteNoPermissionError:
            case NSFileReadNoPermissionError:
                return EACCES;
            case NSFeatureUnsupportedError:
                return ENOTSUP;
            default:
                return EIO;
        }
    }
}
