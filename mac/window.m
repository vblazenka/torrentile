// Puts the close, minimise and zoom buttons where the design has them: in line with the link field. macOS
// only offers places near the top edge, and moves them back whenever it lays out the title bar.
#import <AppKit/AppKit.h>

// The middle of the first button from the left edge, that of all from the top, and from one to the next.
#define FIRST_X 26
#define CENTER_Y 38
#define STEP 20

@interface TorrentileButtons : NSObject
@end

@implementation TorrentileButtons {
    bool _moving;
    bool _waiting;
}

- (void)place:(NSWindow *)window {
    if (_moving) return;
    _moving = true;
    NSWindowButton kinds[] = {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton};
    for (int i = 0; i < 3; i++) {
        NSButton *button = [window standardWindowButton:kinds[i]];
        NSView *bar = button.superview;
        // In full screen, the title bar is lower and slides in from the top. They stay as they are there.
        if (!bar || NSHeight(bar.bounds) < CENTER_Y + NSHeight(button.frame) / 2) continue;
        CGFloat y = bar.isFlipped ? CENTER_Y : NSHeight(bar.bounds) - CENTER_Y;
        NSPoint at = NSMakePoint(FIRST_X + i * STEP - NSWidth(button.frame) / 2, y - NSHeight(button.frame) / 2);
        if (!NSEqualPoints(button.frame.origin, at)) [button setFrameOrigin:at];
    }
    _moving = false;
}

- (void)resized:(NSNotification *)note {
    [self place:note.object];
}

- (void)moved:(NSNotification *)note {
    NSView *view = note.object;
    if (_moving || _waiting || !view.window) return;
    _waiting = true;
    // macOS is still moving it, and would undo what is done now.
    __weak NSWindow *window = view.window;
    [NSRunLoop.mainRunLoop performInModes:@[NSRunLoopCommonModes] block:^{
        self->_waiting = false;
        if (window) [self place:window];
    }];
}
@end

// Call it once there is a window.
void torrentile_window_place_buttons(void) {
    static TorrentileButtons *buttons;
    if (buttons) return;
    buttons = [TorrentileButtons new];
    for (NSWindow *window in NSApp.windows) {
        NSButton *close = [window standardWindowButton:NSWindowCloseButton];
        if (!close || !(window.styleMask & NSWindowStyleMaskFullSizeContentView)) continue;
        [buttons place:window];
        [NSNotificationCenter.defaultCenter addObserver:buttons selector:@selector(resized:) name:NSWindowDidResizeNotification object:window];
        for (NSView *view in @[close, close.superview]) {
            view.postsFrameChangedNotifications = YES;
            [NSNotificationCenter.defaultCenter addObserver:buttons selector:@selector(moved:) name:NSViewFrameDidChangeNotification object:view];
        }
    }
}
