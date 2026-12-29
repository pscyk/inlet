// Exercise the real keyboard and accessibility bridge without presenting a window,
// enabling assistive access, or posting events to the Mac's event queue.
#import "Access.h"
#include <assert.h>

static NSPoint lastPress;
static NSUInteger presses;

void INAccessClick(double x, double y) {
    lastPress = NSMakePoint(x, y);
    ++presses;
}

static BOOL key(NSString *text, NSEventModifierFlags flags, BOOL repeat) {
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags timestamp:0 windowNumber:0 context:nil characters:text
        charactersIgnoringModifiers:text isARepeat:repeat keyCode:0];
    return INAccessKey(event);
}

static void draw(NSView *view, const char *name, uint64_t identity, double x) {
    INAccessBegin();
    INAccessItem("Today", 5, 4, 4, 26, 26, 101);
    INAccessItem(name, strlen(name), x, 30, 80, 24, identity);
    INAccessEnd(view);
}

static void transition(NSView *view, const char *before, const char *after, uint64_t identity) {
    INAccessReset();
    draw(view, before, identity, 20);
    assert(!key(@"\t", NSEventModifierFlagCommand, NO));
    assert(key(@"\t", 0, NO) && key(@"\t", 0, NO));
    assert(key(@"\r", 0, NO));
    assert(NSEqualPoints(lastPress, NSMakePoint(60, 42)));
    NSUInteger oldCount = presses;

    // Return on the same control should still work after its action changes the label.
    draw(view, after, identity, 20);
    id<NSAccessibilityButton> button = INAccessChildren().lastObject;
    assert([button.accessibilityLabel isEqualToString:@(after)]);
    assert([(id)button isAccessibilityFocused]);
    assert(key(@"\r", 0, YES) && presses == oldCount); // ignore held key
    assert(key(@"\r", 0, NO) && presses == oldCount + 1);

    // A resize must preserve focus and use the updated activation point.
    draw(view, after, identity, 54);
    assert(key(@" ", 0, NO) && NSEqualPoints(lastPress, NSMakePoint(94, 42)));

    // A different page can reuse the same slot, label, and geometry.
    id<NSAccessibilityButton> stale = INAccessChildren().lastObject;
    draw(view, after, identity + 1, 54);
    assert(!key(@"\r", 0, NO));
    assert(![stale accessibilityPerformPress]);
    assert(presses == oldCount + 2);
}

static void sliderAndSelection(NSView *view) {
    INAccessReset();
    INAccessBegin();
    INAccessItem("Seek", 4, 20, 50, 200, 20, 501);
    INAccessSlider(50, 100, 10, "50 seconds", 10);
    INAccessItem("Today", 5, 10, 5, 24, 24, 101);
    INAccessSelection(1);
    INAccessItem("Timer sound", 11, 10, 90, 240, 26, 502);
    INAccessSelection(2);
    INAccessEnd(view);

    NSArray *items = INAccessChildren();
    id slider = items.firstObject;
    assert(![items[1] isAccessibilitySelectorAllowed:@selector(accessibilityPerformIncrement)]);
    assert(![items[1] isAccessibilitySelectorAllowed:@selector(accessibilityPerformDecrement)]);
    assert(![items[1] isAccessibilitySelectorAllowed:@selector(setAccessibilityValue:)]);
    assert([slider isAccessibilitySelectorAllowed:@selector(accessibilityPerformIncrement)]);
    assert(![slider isAccessibilitySelectorAllowed:@selector(accessibilityPerformPress)]);
    assert([[slider accessibilityRole] isEqual:NSAccessibilitySliderRole]);
    assert([[slider accessibilityValueDescription] isEqual:@"50 seconds"]);
    assert([[slider accessibilityMinValue] isEqual:@0] && [[slider accessibilityMaxValue] isEqual:@100]);
    assert([items[1] isAccessibilitySelected] && [[items[1] accessibilityValueDescription] isEqual:@"Selected"]);
    assert([[items[2] accessibilityValueDescription] isEqual:@"On"]);

    // Arrow keys change only the focused slider. The fixture just records hit coordinates.
    NSString *right = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
    NSString *left = [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
    assert(key(@"\t", 0, NO) && key(right, 0, NO));
    assert([[slider accessibilityValue] isEqual:@60] && NSEqualPoints(lastPress, NSMakePoint(140, 60)));
    assert(key(left, 0, NO) && [[slider accessibilityValue] isEqual:@50]);
    [slider setAccessibilityValue:@99];
    assert(key(right, 0, NO) && [[slider accessibilityValue] isEqual:@100]);
    assert(lastPress.x > 219 && lastPress.x < 220); // inside the exclusive right edge
    [slider setAccessibilityValue:@1];
    assert(key(left, 0, NO) && [[slider accessibilityValue] isEqual:@0]);
    assert(NSEqualPoints(lastPress, NSMakePoint(20, 60)));
    NSUInteger count = presses;
    [slider setAccessibilityValue:@(NAN)];
    assert(presses == count && ![slider accessibilityPerformPress]);

    INAccessBegin();
    INAccessItem("Today", 5, 10, 5, 24, 24, 101);
    INAccessItem("Timer sound", 11, 10, 90, 240, 26, 502);
    INAccessSelection(0);
    INAccessEnd(view);
    assert(![INAccessChildren().firstObject isAccessibilitySelected]);
    assert([[INAccessChildren().lastObject accessibilityValueDescription] isEqual:@"Off"]);
    assert(![slider accessibilityPerformIncrement] && ![slider accessibilityPerformDecrement]);
    [slider setAccessibilityValue:@25];
    assert(presses == count && ![slider isAccessibilityFocused]);
}

int main(void) {
    @autoreleasepool {
        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 456, 310)];
        transition(view, "Reset defaults", "Confirm reset", 201);
        transition(view, "Start timer", "Pause", 301);
        transition(view, "Play", "Pause", 401);
        assert(key(@"\t", NSEventModifierFlagShift, NO));
        assert(key(@" ", 0, NO) && NSEqualPoints(lastPress, NSMakePoint(94, 42)));
        assert(key(@"\t", 0, NO));
        assert(key(@"\r", 0, NO) && NSEqualPoints(lastPress, NSMakePoint(17, 17)));
        // Reordering should move the focused identity, not the focus to another key.
        INAccessBegin();
        INAccessItem("Other", 5, 10, 20, 32, 32, 999);
        assert(INAccessItem("Today", 5, 30, 8, 26, 26, 101));
        INAccessEnd(view);
        assert(key(@" ", 0, NO) && NSEqualPoints(lastPress, NSMakePoint(43, 21)));
        sliderAndSelection(view);
        INAccessBegin();
        INAccessEnd(nil);
        assert(!INAccessChildren().count && !key(@"\r", 0, NO));
        puts("PASS: keyboard focus, changing labels, selection, slider bounds and stale controls");
    }
}
