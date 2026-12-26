#import "Access.h"

@interface INButtonElement : NSAccessibilityElement <NSAccessibilityButton>
@property(nonatomic, copy) NSString *name;
@property(nonatomic) NSRect rect, nextRect;
@end

static NSArray<INButtonElement *> *buttons;
static NSMutableArray<INButtonElement *> *pending;
static __weak INButtonElement *focused;

@implementation INButtonElement
- (id)accessibilityParent { return [super accessibilityParent]; }
- (NSString *)accessibilityLabel { return self.name; }
- (NSRect)accessibilityFrame {
    NSView *view = self.accessibilityParent;
    if (!view.window) return NSZeroRect;
    NSRect box = self.rect;
    box.origin.x += NSMinX(view.bounds);
    box.origin.y = view.isFlipped ? NSMinY(view.bounds) + NSMinY(box) : NSMaxY(view.bounds) - NSMaxY(box);
    return [view.window convertRectToScreen:[view convertRect:box toView:nil]];
}
- (BOOL)isAccessibilityFocused { return focused == self; }
- (void)setAccessibilityFocused:(BOOL)value {
    if (!value) {
        if (focused == self) focused = nil;
    } else if (focused != self && [buttons containsObject:self]) {
        focused = self;
        NSAccessibilityPostNotification(self, NSAccessibilityFocusedUIElementChangedNotification);
    }
}
- (BOOL)accessibilityPerformPress {
    // An assistive client can still hold a button after switching pages.
    if (![buttons containsObject:self]) return NO;
    INAccessClick(NSMidX(self.rect), NSMidY(self.rect));
    return YES;
}
@end

void INAccessBegin(void) {
    if (!pending) pending = [NSMutableArray array];
    [pending removeAllObjects];
}

int INAccessItem(const void *label, size_t count, double x, double y, double w, double h) {
    if (!label || !count || !isfinite(x) || !isfinite(y) || !isfinite(w) || !isfinite(h)
        || w <= 0 || h <= 0) return 0;
    NSString *name = [[NSString alloc] initWithBytes:label length:count encoding:NSUTF8StringEncoding];
    if (!name.length) return 0;
    NSUInteger index = pending.count;
    INButtonElement *button = index < buttons.count ? buttons[index] : nil;
    if (![button.name isEqualToString:name]) {
        button = [INButtonElement new];
        button.name = name;
        button.accessibilityRole = NSAccessibilityButtonRole;
        button.accessibilityEnabled = YES;
    }
    button.nextRect = NSMakeRect(x, y, w, h);
    [pending addObject:button];
    return button == focused;
}

void INAccessEnd(NSView *view) {
    if (!view) [pending removeAllObjects];
    for (INButtonElement *button in pending) {
        button.rect = button.nextRect;
        if (button.accessibilityParent != view) button.accessibilityParent = view;
    }
    // Position-only changes during animation should not interrupt VoiceOver.
    if ([buttons isEqualToArray:pending]) return;
    buttons = pending.copy;
    if (focused && ![buttons containsObject:focused]) INAccessReset();
    if (view) NSAccessibilityPostNotification(view, NSAccessibilityLayoutChangedNotification);
}

NSArray *INAccessChildren(void) { return buttons ?: @[]; }
void INAccessReset(void) { focused = nil; }

BOOL INAccessKey(NSEvent *event) {
    if (!buttons.count || event.type != NSEventTypeKeyDown ||
        (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption))) {
        return NO;
    }
    NSString *key = event.charactersIgnoringModifiers;
    if (key.length != 1) return NO;
    BOOL backwards;
    switch ([key characterAtIndex:0]) {
        case NSBackTabCharacter: case NSLeftArrowFunctionKey: case NSUpArrowFunctionKey:
            backwards = YES;
            break;
        case NSTabCharacter: case NSRightArrowFunctionKey: case NSDownArrowFunctionKey:
            backwards = (event.modifierFlags & NSEventModifierFlagShift) != 0;
            break;
        case NSCarriageReturnCharacter: case NSEnterCharacter: case NSNewlineCharacter: case ' ':
            if (!focused) return NO;
            return event.isARepeat || [focused accessibilityPerformPress];
        default:
            return NO;
    }
    NSUInteger n = buttons.count;
    NSUInteger i = focused ? [buttons indexOfObjectIdenticalTo:focused] : NSNotFound;
    if (i == NSNotFound) i = backwards ? n - 1 : 0;
    else i = backwards ? (i + n - 1) % n : (i + 1) % n;
    buttons[i].accessibilityFocused = YES;
    return YES;
}
