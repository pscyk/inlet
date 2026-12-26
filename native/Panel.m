// The AppKit host keeps the window nonactivating. All layout, animation,
// interaction and activity selection run in the Blood event loop.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach_time.h>
#import "Bridge.h"

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
extern void INSensorsStart(void);
extern void INMediaStart(void);

static NSPanel *panel;
static NSScreen *screen;
static void *pool;
static double notch, bar;
static int pending;
static double scroll;
static BOOL previewing;
static NSTrackingArea *tracking;

@interface InletView : NSView
@end
@implementation InletView
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (tracking) [self removeTrackingArea:tracking];
    tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingActiveAlways | NSTrackingInVisibleRect |
        NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved owner:self userInfo:nil];
    [self addTrackingArea:tracking];
}
- (void)mouseEntered:(NSEvent *)event { pending = 8; }
- (void)mouseMoved:(NSEvent *)event { pending = 8; }
- (void)mouseExited:(NSEvent *)event { pending = 8; }
- (void)mouseDown:(NSEvent *)event { pending = 1; }
- (void)mouseDragged:(NSEvent *)event { pending = 2; }
- (void)mouseUp:(NSEvent *)event { pending = 3; }
- (void)rightMouseDown:(NSEvent *)event { pending = 4; }
- (void)scrollWheel:(NSEvent *)event {
    if (event.momentumPhase != NSEventPhaseNone) return;
    BOOL horizontal = fabs(event.scrollingDeltaX) > fabs(event.scrollingDeltaY);
    scroll = horizontal ? event.scrollingDeltaX : event.scrollingDeltaY;
    if (!event.hasPreciseScrollingDeltas) scroll *= 10;
    pending = horizontal ? 6 : 5;
}
@end

static void chooseScreen(void) {
    screen = NSScreen.screens.firstObject ?: NSScreen.mainScreen;
    for (NSScreen *display in NSScreen.screens)
        if (display.safeAreaInsets.top > 0) { screen = display; break; }
    notch = 0;
    bar = 32;
    if (screen.safeAreaInsets.top > 0) {
        NSRect left = screen.auxiliaryTopLeftArea, right = screen.auxiliaryTopRightArea;
        notch = MAX(160, NSMinX(right) - NSMaxX(left));
        bar = screen.safeAreaInsets.top;
    }
    pending = 8;
}

@interface Host : NSObject <NSApplicationDelegate>
@end
@implementation Host
- (void)applicationDidChangeScreenParameters:(NSNotification *)note { chooseScreen(); }
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    pending = 9;
    return NO;
}
- (void)wake:(NSNotification *)note { chooseScreen(); }
@end
static Host *host;

static double continuousTime(void) {
    static mach_timebase_info_data_t info;
    if (!info.denom) mach_timebase_info(&info);
    return (double)mach_continuous_time() * info.numer / info.denom / 1e9;
}

double INStart(int preview) {
    pool = objc_autoreleasePoolPush();
    [NSApplication sharedApplication];
    previewing = preview;
    if (!previewing) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        host = [Host new];
        NSApp.delegate = host;
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(wake:)
            name:NSWorkspaceDidWakeNotification object:nil];
        [NSApp finishLaunching];
        chooseScreen();
        panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,1,1)
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        panel.title = @"Inlet";
        panel.backgroundColor = NSColor.clearColor;
        panel.opaque = NO;
        panel.hasShadow = YES;
        panel.hidesOnDeactivate = NO;
        panel.acceptsMouseMovedEvents = YES;
        panel.releasedWhenClosed = NO;
        panel.level = NSStatusWindowLevel + 2;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
            NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary |
            NSWindowCollectionBehaviorIgnoresCycle;
        InletView *view = [[InletView alloc] initWithFrame:panel.contentView.bounds];
        view.wantsLayer = YES;
        view.layer = [CALayer layer];
        panel.contentView = view;
        INSensorsStart();
        INMediaStart();
    }
    return continuousTime();
}

void INNext(double wait, INEvent *e) {
    objc_autoreleasePoolPop(pool);
    pool = objc_autoreleasePoolPush();
    scroll = 0;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:wait];
    while (!pending) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end
            inMode:NSDefaultRunLoopMode dequeue:YES];
        if (!event) break;
        [NSApp sendEvent:event];
        [NSApp updateWindows];
        if (end.timeIntervalSinceNow <= 0) break;
    }
    NSPoint pointer = NSEvent.mouseLocation;
    *e = (INEvent){continuousTime(), pointer.x - NSMidX(screen.frame),
        NSMaxY(screen.frame) - pointer.y - (notch ? 0 : 3), scroll, notch, bar,
        pending, NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion};
    pending = 0;
}

void INPresent(CGImageRef image, double w, double h, NSString *tip) {
    if (previewing) return;
    NSRect frame = NSMakeRect(round(NSMidX(screen.frame) - w/2), NSMaxY(screen.frame) - h - (notch ? 0 : 3), w, h);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL resize = !NSEqualRects(frame, panel.frame);
    if (resize) [panel setFrame:frame display:NO];
    panel.contentView.layer.contents = (__bridge id)image;
    if (![panel.contentView.toolTip isEqualToString:tip])
        panel.contentView.toolTip = tip.length ? tip : nil;
    if (!panel.visible) [panel orderFrontRegardless];
    if (resize) [panel invalidateShadow];
    [CATransaction commit];
}

void INStop(void) {
    [panel orderOut:nil];
    objc_autoreleasePoolPop(pool);
    pool = NULL;
}
int INPref(int key) {
    return [NSUserDefaults.standardUserDefaults boolForKey:[NSString stringWithFormat:@"option%d",key]];
}
void INSave(int key, int value) {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:[NSString stringWithFormat:@"option%d",key]];
}
void INChime(void) { [[NSSound soundNamed:@"Glass"] play]; }
