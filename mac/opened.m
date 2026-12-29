// Files and links that Finder and browsers hand to the app. The `ui` package has no event for them.
//
// macOS sends them as Apple events, never as arguments, and only the main thread receives those. The
// window's loop runs there too, and empties the queue below, so nothing here needs a lock.
#import <AppKit/AppKit.h>

// Anyone can send events, and a web page can send many links. Files only come from programs on this Mac:
// somebody who moves here from another client may open hundreds.
#define MAX_LINKS 64
#define MAX_FILES 10000
// Longer links and paths are refused. Magnet links with dozens of trackers stay far below this.
#define MAX_LENGTH 16384

enum { NOTHING = 0, FILE_PATH = 1, LINK = 2, REFUSED = 3 };

static NSMutableArray<NSString *> *g_waiting;
static NSMutableArray<NSNumber *> *g_kinds;
static bool g_refused;

static void keep(uint32_t kind, NSString *text) {
    if (text.length == 0 || text.length > MAX_LENGTH || g_waiting.count >= (kind == LINK ? MAX_LINKS : MAX_FILES)) {
        g_refused = true;
        return;
    }
    [g_waiting addObject:text];
    [g_kinds addObject:@(kind)];
    // A question in a minimised window would wait unseen.
    for (NSWindow *w in NSApp.windows) {
        if (w.miniaturized) [w deminiaturize:nil];
    }
}

@interface TorrentileOpener : NSObject
@end

@implementation TorrentileOpener
- (void)link:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)reply;
    keep(LINK, [event paramDescriptorForKeyword:keyDirectObject].stringValue);
}

- (void)files:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)reply;
    NSAppleEventDescriptor *list = [[event paramDescriptorForKeyword:keyDirectObject] coerceToDescriptorType:typeAEList];
    for (NSInteger i = 1; i <= list.numberOfItems; i++) {
        NSURL *url = [list descriptorAtIndex:i].fileURLValue;
        keep(FILE_PATH, url.isFileURL ? url.path : nil);
    }
}

- (void)launching:(NSNotification *)note {
    (void)note;
    NSAppleEventManager *events = NSAppleEventManager.sharedAppleEventManager;
    [events setEventHandler:self andSelector:@selector(link:reply:) forEventClass:kInternetEventClass andEventID:kAEGetURL];
    [events setEventHandler:self andSelector:@selector(files:reply:) forEventClass:kCoreEventClass andEventID:kAEOpenDocuments];
}
@end

// Call before the first window opens: an app that is started to open something is told so right then.
void torrentile_opened_listen(void) {
    static TorrentileOpener *opener;
    if (opener) return;
    opener = [TorrentileOpener new];
    g_waiting = [NSMutableArray new];
    g_kinds = [NSMutableArray new];
    [NSNotificationCenter.defaultCenter addObserver:opener selector:@selector(launching:) name:NSApplicationWillFinishLaunchingNotification object:nil];
}

// Takes the oldest item, puts its text in `out` as UTF-8 and returns its kind.
uint32_t torrentile_opened_next(uint8_t *out, uint64_t room, uint64_t *len) {
    *len = 0;
    if (g_waiting.count > 0) {
        NSString *text = g_waiting.firstObject;
        uint32_t kind = g_kinds.firstObject.unsignedIntValue;
        [g_waiting removeObjectAtIndex:0];
        [g_kinds removeObjectAtIndex:0];
        NSData *bytes = [text dataUsingEncoding:NSUTF8StringEncoding];
        if (!bytes || bytes.length > room) return REFUSED;
        memcpy(out, bytes.bytes, bytes.length);
        *len = bytes.length;
        return kind;
    }
    if (!g_refused) return NOTHING;
    g_refused = false;
    return REFUSED;
}

// Shows a message and waits for OK. For when there will be no window to show it in.
void torrentile_opened_explain(const uint8_t *title, uint64_t title_len, const uint8_t *text, uint64_t text_len) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSAlert *alert = [NSAlert new];
        alert.messageText = [[NSString alloc] initWithBytes:title length:title_len encoding:NSUTF8StringEncoding] ?: @"";
        alert.informativeText = [[NSString alloc] initWithBytes:text length:text_len encoding:NSUTF8StringEncoding] ?: @"";
        [NSApp activateIgnoringOtherApps:YES];
        [alert runModal];
    }
}
