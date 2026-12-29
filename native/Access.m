#import "Access.h"

@interface INButtonElement : NSAccessibilityElement <NSAccessibilityButton>
@property(nonatomic, copy) NSString *name;
@property(nonatomic) NSRect rect, nextRect;
@property(nonatomic) uint64_t identity;
@property(nonatomic) double current, maximum, step;
@property(nonatomic, copy) NSString *descriptionText;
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
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    if (selector == @selector(accessibilityPerformIncrement) ||
        selector == @selector(accessibilityPerformDecrement) ||
        selector == @selector(setAccessibilityValue:)) return self.maximum > 0;
    if (selector == @selector(accessibilityPerformPress)) return self.maximum == 0;
    return [super isAccessibilitySelectorAllowed:selector];
}
- (id)accessibilityValue { return self.maximum > 0 ? @(self.current) : nil; }
- (NSString *)accessibilityValueDescription { return self.descriptionText; }
- (id)accessibilityMinValue { return self.maximum > 0 ? @0 : nil; }
- (id)accessibilityMaxValue { return self.maximum > 0 ? @(self.maximum) : nil; }
- (BOOL)moveSlider:(double)value {
    if (self.maximum <= 0 || !isfinite(value) || ![buttons containsObject:self]) return NO;
    self.current = fmin(self.maximum,fmax(0,value));
    // Route keyboard and VoiceOver through the same hit regions as a drag.
    double dx = fmin(self.rect.size.width - 0.0001, self.rect.size.width * self.current / self.maximum);
    INAccessClick(NSMinX(self.rect) + dx, NSMidY(self.rect));
    return YES;
}
- (void)setAccessibilityValue:(id)value {
    if ([value isKindOfClass:NSNumber.class]) [self moveSlider:[value doubleValue]];
}
- (BOOL)accessibilityPerformIncrement { return [self moveSlider:self.current + self.step]; }
- (BOOL)accessibilityPerformDecrement { return [self moveSlider:self.current - self.step]; }
- (BOOL)accessibilityPerformPress {
    if (self.maximum > 0) return NO;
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

int INAccessItem(const void *label, size_t count, double x, double y, double w, double h, uint64_t identity) {
    if (!label || !count || !isfinite(x) || !isfinite(y) || !isfinite(w) || !isfinite(h)
        || w <= 0 || h <= 0) return 0;
    NSString *name = [[NSString alloc] initWithBytes:label length:count encoding:NSUTF8StringEncoding];
    if (!name.length) return 0;
    NSUInteger index = pending.count;
    INButtonElement *button = index < buttons.count ? buttons[index] : nil;
    // A control may change label and move in the tab order. Only explicit
    // identities can carry focus across that change. Never reuse a button
    // just because an unrelated tab happens to use the same coordinates.
    if (identity && button.identity != identity) {
        button = nil;
        for (INButtonElement *item in buttons) {
            if (item.identity == identity && ![pending containsObject:item]) { button = item; break; }
        }
    }
    if (!button || button.identity != identity || [pending containsObject:button] ||
        (!identity && ![button.name isEqualToString:name])) {
        button = [INButtonElement new];
        button.name = name;
        button.identity = identity;
        button.accessibilityRole = NSAccessibilityButtonRole;
        button.accessibilityEnabled = YES;
    }
    if (![button.name isEqualToString:name]) {
        button.name = name;
        if (focused == button) NSAccessibilityPostNotification(button, NSAccessibilityTitleChangedNotification);
    }
    button.maximum = 0;
    button.step = 0;
    button.descriptionText = nil;
    button.accessibilitySelected = NO;
    button.nextRect = NSMakeRect(x, y, w, h);
    [pending addObject:button];
    return button == focused;
}

void INAccessSlider(double value, double maximum, double step, const void *label, size_t count) {
    INButtonElement *item = pending.lastObject;
    if (!item || !(maximum > 0) || !isfinite(maximum)) return;
    item.accessibilityRole = NSAccessibilitySliderRole;
    item.current = fmax(0,fmin(maximum,value));
    item.maximum = maximum;
    item.step = step;
    item.descriptionText = [[NSString alloc] initWithBytes:label length:count encoding:NSUTF8StringEncoding];
}
void INAccessSelection(int selected) {
    INButtonElement *item = pending.lastObject;
    item.accessibilitySelected = selected == 1;
    item.descriptionText = selected == 1 ? @"Selected" : selected == 2 ? @"On" : @"Off";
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
    if (focused.maximum > 0) {
        if ([key characterAtIndex:0] == NSLeftArrowFunctionKey) return [focused accessibilityPerformDecrement];
        if ([key characterAtIndex:0] == NSRightArrowFunctionKey) return [focused accessibilityPerformIncrement];
    }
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
