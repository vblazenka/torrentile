// Checks that mac/window.m keeps the window buttons in their place whatever macOS does to the title bar.
// The window is made as the `ui` package makes ours.
#import <AppKit/AppKit.h>

void torrentile_window_place_buttons(void);

static NSWindow *window;
static int failed;

// Where the buttons are, in points from the left and from the top.
static bool placed(void) {
    for (int i = 0; i < 3; i++) {
        NSButton *button = [window standardWindowButton:(NSWindowButton)i];
        NSRect at = [button convertRect:button.bounds toView:nil];
        if (fabs(NSMidX(at) - (26 + 20 * i)) > 0.1 || fabs(NSHeight(window.frame) - NSMidY(at) - 38) > 0.1) return false;
    }
    return true;
}

static void check(const char *after, bool expected) {
    [window layoutIfNeeded];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    if (placed() == expected) return;
    printf("FAIL the window buttons are %s after: %s\n", expected ? "out of place" : "in the way", after);
    failed = 1;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 1180, 740) styleMask:style backing:NSBackingStoreBuffered defer:NO];
        window.titlebarAppearsTransparent = YES;
        window.titleVisibility = NSWindowTitleHidden;
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"test"];
        window.toolbar = toolbar;
        window.toolbarStyle = NSWindowToolbarStyleUnified;
        [window orderFrontRegardless];
        torrentile_window_place_buttons();
        check("opening", true);
        [window setFrame:NSMakeRect(100, 100, 900, 600) display:YES];
        if (!placed()) { printf("FAIL the window buttons jump while the window is resized\n"); failed = 1; }
        check("resizing", true);
        window.title = @"other";
        check("a new title", true);
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        check("a new appearance", true);
        // The `ui` package takes the toolbar away in full screen. The bar is too low for our place then.
        window.toolbar = nil;
        check("the toolbar went away", false);
        window.toolbar = toolbar;
        check("the toolbar came back", true);
    }
    if (!failed) printf("ok   the window buttons stay in line with the link field\n");
    return failed;
}
