// App-local Carbon events only. The system never receives a hotkey registration.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <assert.h>

static unsigned registrations, removals, fired;
static BOOL conflict, failRelease;
static EventHotKeyID lastKey;
static UInt32 lastCode;
static int slots[16];

static OSStatus mockRegister(UInt32 code, UInt32 modifiers, EventHotKeyID key, EventTargetRef target,
                             OptionBits options, EventHotKeyRef *out) {
    assert(modifiers == (controlKey | optionKey));
    assert(options == kEventHotKeyExclusive && target == GetApplicationEventTarget());
    assert(++registrations < 16);
    if (conflict) return eventHotKeyExistsErr;
    lastCode = code;
    lastKey = key;
    *out = (EventHotKeyRef)&slots[registrations];
    return noErr;
}

static OSStatus mockUnregister(EventHotKeyRef ref) {
    assert(ref);
    if (failRelease) {
        failRelease = NO;
        return paramErr;
    }
    removals++;
    return noErr;
}

#define RegisterEventHotKey mockRegister
#define UnregisterEventHotKey mockUnregister
#import "../native/Shortcuts.m"

void INShortcutFired(void) {
    assert(NSThread.isMainThread);
    fired++;
}

static EventRef press(EventHotKeyID key) {
    EventRef event = NULL;
    assert(CreateEvent(NULL, kEventClassKeyboard, kEventHotKeyPressed, GetCurrentEventTime(),
                       kEventAttributeNone, &event) == noErr);
    assert(SetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                             sizeof(key), &key) == noErr);
    return event;
}

static void dispatchPress(EventHotKeyID key) {
    EventRef event = press(key);
    SendEventToEventTarget(event, GetApplicationEventTarget());
    ReleaseEvent(event);
}

// Simulate the panel's custom event loop with no windows or first responder.
static void testAppQueue(EventHotKeyID key) {
    assert(!NSApp.keyWindow);
    EventRef event = press(key);
    EventTargetRef target = GetApplicationEventTarget();
    assert(SetEventParameter(event, kEventParamPostTarget, typeEventTargetRef,
                             sizeof(target), &target) == noErr);
    assert(PostEventToQueue(GetMainEventQueue(), event, kEventPriorityStandard) == noErr);
    ReleaseEvent(event);
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:0.5];
    BOOL receivedWake = NO;
    while (!fired && end.timeIntervalSinceNow > 0) {
        NSEvent *next = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end
            inMode:NSDefaultRunLoopMode dequeue:YES];
        if (!next) break;
        receivedWake = next.type == NSEventTypeApplicationDefined;
        [NSApp sendEvent:next];
        [NSApp updateWindows];
    }
    assert(fired == 1 && receivedWake);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        assert(INSetShortcut(0) && !listener && !registrations);
        assert(!INSetShortcut(-1) && !INSetShortcut(3));
        conflict = YES;
        assert(!INSetShortcut(1) && !listener);
        conflict = NO;
        assert(INSetShortcut(1) && lastCode == kVK_ANSI_I);
        assert(INSetShortcut(1) && registrations == 2);
        EventHotKeyID first = lastKey;
        testAppQueue(first);
        dispatchPress((EventHotKeyID){'test', first.id});
        assert(fired == 1);

        conflict = YES;
        assert(!INSetShortcut(2) && !removals);
        dispatchPress(first);
        assert(fired == 2);
        conflict = NO;
        failRelease = YES;
        assert(!INSetShortcut(2) && removals == 1);
        dispatchPress(first);
        assert(fired == 3);
        assert(INSetShortcut(2) && lastCode == kVK_Space && removals == 2);
        dispatchPress(first);
        assert(fired == 3);
        dispatchPress(lastKey);
        assert(fired == 4);

        assert(INSetShortcut(0) && !listener && !shortcut && removals == 3);
        assert(INSetShortcut(1));
        dispatchPress(first);
        assert(fired == 4);
        INShortcutsStop();
        INShortcutsStop();
        assert(removals == 4 && !listener && !shortcut);
        puts("PASS: app-local hotkey dispatch, conflicts, rollback, stale events and cleanup");
    }
    return 0;
}
