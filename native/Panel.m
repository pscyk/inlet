// The AppKit host is nonactivating until the user requests keyboard focus.
// Blood controls layout, transitions, interaction and activity selection.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach_time.h>
#import "Bridge.h"
#import "Access.h"
#import "Shortcuts.h"

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
extern void INSensorsStart(void);
#import "Media.h"

static NSPanel *panel;
static NSScreen *screen;
static void *pool;
static double notch, bar;
static int pending;
static double scroll;
static BOOL previewing, primaryOnly, testing;
static NSPoint actionPoint;
static NSTrackingArea *tracking;
static BOOL navigating;
static BOOL shortcutRequested;
static int scrollAxis;
void INShortcutFired(void) { shortcutRequested = YES; }
static NSString *const revealRequest = @"in.cyks.Inlet.Reveal";

static BOOL alreadyRunning(void) {
    NSRunningApplication *me = NSRunningApplication.currentApplication;
    if (!me.bundleIdentifier.length) return NO;
    for (NSRunningApplication *app in
         [NSRunningApplication runningApplicationsWithBundleIdentifier:me.bundleIdentifier]) {
        if (app.processIdentifier == me.processIdentifier || app.terminated) continue;
        NSComparisonResult priority = me.launchDate && app.launchDate ?
            [app.launchDate compare:me.launchDate] : NSOrderedSame;
        if (priority == NSOrderedAscending ||
           (priority == NSOrderedSame && app.processIdentifier < me.processIdentifier)) {
            [NSDistributedNotificationCenter.defaultCenter postNotificationName:revealRequest
                object:me.bundleIdentifier userInfo:nil deliverImmediately:YES];
            return YES;
        }
    }
    return NO;
}

@interface InletPanel : NSPanel
@end
@implementation InletPanel
- (BOOL)canBecomeKeyWindow { return navigating; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)resignKeyWindow {
    [super resignKeyWindow];
    navigating = NO;
    INAccessReset();
}
@end

void INKeyboard(int active) {
    navigating = active;
    if (navigating) {
        [panel makeKeyWindow];
        [panel makeFirstResponder:panel.contentView];
    } else {
        INAccessReset();
        if (panel.keyWindow) [panel resignKeyWindow];
    }
}
void INAccessClick(double x, double y) {
    actionPoint = [panel convertPointToScreen:NSMakePoint(x, panel.contentView.bounds.size.height - y)];
    pending = 11;
}

@interface InletView : NSView
@end
@implementation InletView
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityLabel { return @"Inlet"; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSArray *)accessibilityChildren { return INAccessChildren(); }
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) { pending = 12; return; }
    NSString *key = event.charactersIgnoringModifiers;
    if ((event.modifierFlags & NSEventModifierFlagCommand) && [key isEqual:@","]) {
        pending = 18; INAccessReset(); return;
    }
    if (!(event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagOption|NSEventModifierFlagControl))
        && key.length == 1 && [key characterAtIndex:0] >= '1' && [key characterAtIndex:0] <= '4') {
        pending = 14 + [key characterAtIndex:0] - '1'; INAccessReset(); return;
    }
    if (INAccessKey(event)) { if (!pending) pending = 8; return; }
    [super keyDown:event];
}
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
- (void)mouseEntered:(NSEvent *)event { if (!pending) pending = 8; }
- (void)mouseMoved:(NSEvent *)event { if (!pending) pending = 8; }
- (void)mouseExited:(NSEvent *)event { if (!pending) pending = 8; }
- (void)mouseDown:(NSEvent *)event { actionPoint = [self.window convertPointToScreen:event.locationInWindow];
    INAccessReset();
    pending = (event.modifierFlags & NSEventModifierFlagOption) ? 10 : 1; }
- (void)mouseDragged:(NSEvent *)event { actionPoint = [self.window convertPointToScreen:event.locationInWindow]; pending = 2; }
- (void)mouseUp:(NSEvent *)event { actionPoint = [self.window convertPointToScreen:event.locationInWindow]; pending = 3; }
- (void)rightMouseDown:(NSEvent *)event { actionPoint = [self.window convertPointToScreen:event.locationInWindow]; pending = 4; }
- (void)scrollWheel:(NSEvent *)event {
    if (event.momentumPhase != NSEventPhaseNone) return;
    if (event.phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) {
        scrollAxis = 0;
        pending = 19;
        return;
    }
    if (event.phase & NSEventPhaseBegan) scrollAxis = 0;
    double dx = fabs(event.scrollingDeltaX), dy = fabs(event.scrollingDeltaY);
    if (dx == 0 && dy == 0) return;
    if (!scrollAxis || event.phase == NSEventPhaseNone) {
        // A diagonal skip should never also change the system volume.
        if (MAX(dx,dy) < 1.3 * MIN(dx,dy)) return;
        scrollAxis = dx > dy ? 6 : 5;
    }
    BOOL horizontal = scrollAxis == 6;
    scroll = horizontal ? event.scrollingDeltaX : event.scrollingDeltaY;
    if (!event.hasPreciseScrollingDeltas) scroll *= 10;
    pending = horizontal ? 6 : 5;
}
@end

static void chooseScreen(void) {
    screen = NSScreen.screens.firstObject ?: NSScreen.mainScreen;
    if (!primaryOnly) for (NSScreen *display in NSScreen.screens)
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
- (void)reveal:(NSNotification *)note { pending = 9; }
- (void)motionChanged:(NSNotification *)note { if (!pending) pending = 8; }
@end
static Host *host;

static double continuousTime(void) {
    static mach_timebase_info_data_t info;
    if (!info.denom) mach_timebase_info(&info);
    return (double)mach_continuous_time() * info.numer / info.denom / 1e9;
}

double INStart(int mode) {
    pool = objc_autoreleasePoolPush();
    [NSApplication sharedApplication];
    previewing = mode == 1;
    testing = mode == 2;
    if (!previewing && !testing && alreadyRunning()) return -1;
    if (!previewing) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        host = [Host new];
        NSApp.delegate = host;
        if (!testing)
            [NSDistributedNotificationCenter.defaultCenter addObserver:host selector:@selector(reveal:)
                name:revealRequest object:NSBundle.mainBundle.bundleIdentifier];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(motionChanged:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(wake:)
            name:NSWorkspaceDidWakeNotification object:nil];
        [NSApp finishLaunching];
        chooseScreen();
        panel = [[InletPanel alloc] initWithContentRect:NSMakeRect(0,0,1,1)
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        panel.title = @"Inlet";
        panel.backgroundColor = NSColor.clearColor;
        panel.opaque = NO;
        panel.hasShadow = NO;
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
        if (!testing) {
            INSensorsStart();
            INMediaStart();
        }
    }
    return continuousTime();
}

void INNext(double wait, INEvent *e) {
    objc_autoreleasePoolPop(pool);
    pool = objc_autoreleasePoolPush();
    scroll = 0;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:wait];
    while (!pending && !shortcutRequested) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end
            inMode:NSDefaultRunLoopMode dequeue:YES];
        if (!event) break;
        [NSApp sendEvent:event];
        [NSApp updateWindows];
        if (end.timeIntervalSinceNow <= 0) break;
    }
    if (!pending && shortcutRequested) { pending = 13; shortcutRequested = NO; }
    NSPoint pointer = ((pending >= 1 && pending <= 4) || pending == 11) ? actionPoint : NSEvent.mouseLocation;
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
    INUpdateWave(panel.contentView.layer, h);
    if ((tip.length || panel.contentView.toolTip) && ![panel.contentView.toolTip isEqualToString:tip])
        panel.contentView.toolTip = tip.length ? tip : nil;
    if (!panel.visible) [panel orderFrontRegardless];
    if (resize) [panel invalidateShadow];
    [CATransaction commit];
    INAccessEnd(panel.contentView);
}

BOOL INPanelLive(void) { return panel != nil && !previewing; }
double INNow(void) { return continuousTime(); }
void INStop(void) {
    if (host) {
        [NSDistributedNotificationCenter.defaultCenter removeObserver:host];
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:host];
    }
    INShortcutsStop();
    if (!testing && panel) INMediaStop();
    [panel orderOut:nil];
    objc_autoreleasePoolPop(pool);
    pool = NULL;
}
void INChime(void) { [[NSSound soundNamed:@"Glass"] play]; }

void INHaptic(void) {
    [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternAlignment
        performanceTime:NSHapticFeedbackPerformanceTimeNow];
}
void INSetScreen(int mode) {
    primaryOnly = mode == 1;
    if (!previewing) chooseScreen();
}
