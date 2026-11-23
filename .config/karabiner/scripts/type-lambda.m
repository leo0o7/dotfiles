#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <unistd.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>

int main(void) {
    @autoreleasepool {
        const char *home = getenv("HOME");
        if (!home) return 1;
        char lockPath[PATH_MAX];
        snprintf(lockPath, sizeof(lockPath), "%s/.cache/karabiner/type-lambda.lock", home);
        int lockFD = open(lockPath, O_CREAT | O_RDWR, 0600);
        if (lockFD < 0 || flock(lockFD, LOCK_EX) != 0) return 1;

        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        NSMutableArray<NSPasteboardItem *> *savedItems = [NSMutableArray array];

        for (NSPasteboardItem *item in pasteboard.pasteboardItems) {
            NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
            for (NSPasteboardType type in item.types) {
                NSData *data = [item dataForType:type];
                if (data) [copy setData:data forType:type];
            }
            [savedItems addObject:copy];
        }

        [pasteboard clearContents];
        if (![pasteboard setString:@"λ" forType:NSPasteboardTypeString]) return 1;

        CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
        if (!source) return 1;
        CGEventRef down = CGEventCreateKeyboardEvent(source, kVK_ANSI_V, true);
        CGEventRef up = CGEventCreateKeyboardEvent(source, kVK_ANSI_V, false);
        CFRelease(source);
        if (!down || !up) return 1;

        CGEventSetFlags(down, kCGEventFlagMaskCommand);
        CGEventSetFlags(up, kCGEventFlagMaskCommand);
        CGEventPost(kCGSessionEventTap, down);
        CGEventPost(kCGSessionEventTap, up);
        CFRelease(down);
        CFRelease(up);

        // Let the receiving app read the pasteboard before restoring its prior items.
        usleep(50000);
        [pasteboard clearContents];
        if (savedItems.count > 0 && ![pasteboard writeObjects:savedItems]) return 1;
        flock(lockFD, LOCK_UN);
        close(lockFD);
    }
    return 0;
}
