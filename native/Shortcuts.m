#import "Shortcuts.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

static EventHandlerRef listener;
static EventHotKeyRef shortcut;
static int activeChoice;
static UInt32 nextID, activeID;
static const OSType signature = 'Inlt';

static OSStatus pressed(__unused EventHandlerCallRef call, EventRef event, __unused void *context) {
    EventHotKeyID key = {0};
    if (!shortcut || GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
            NULL, sizeof(key), NULL, &key) != noErr ||
        key.signature != signature || key.id != activeID) return eventNotHandledErr;
    INShortcutFired();
    // Carbon can dispatch inside nextEventMatchingMask: without returning an
    // NSEvent. Wake the host immediately, before another input replaces its
    // pending action. This event stays in our own application queue.
    NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
        location:NSZeroPoint modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:0 context:nil subtype:0 data1:0 data2:0];
    [NSApp postEvent:wake atStart:YES];
    return noErr;
}

static void removeUnusedHandler(void) {
    if (!shortcut && listener && RemoveEventHandler(listener) == noErr) listener = NULL;
}

int INSetShortcut(int choice) {
    if (choice < 0 || choice > 2) return 0;
    if (choice == activeChoice) return 1;
    if (!choice) {
        if (UnregisterEventHotKey(shortcut) != noErr) return 0;
        shortcut = NULL;
        activeChoice = 0;
        removeUnusedHandler();
        return 1;
    }

    EventTargetRef target = GetApplicationEventTarget();
    const EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    if (!target || (!listener && InstallEventHandler(target, pressed, 1, &type, NULL, &listener) != noErr)) return 0;

    // Register first so a conflict never costs the working shortcut. A unique
    // ID also rejects presses still queued from a previous registration.
    EventHotKeyID key = {signature, ++nextID};
    EventHotKeyRef candidate = NULL;
    UInt32 code = choice == 1 ? kVK_ANSI_I : kVK_Space;
    if (RegisterEventHotKey(code, controlKey | optionKey, key, target, kEventHotKeyExclusive, &candidate) != noErr) {
        removeUnusedHandler();
        return 0;
    }
    if (shortcut && UnregisterEventHotKey(shortcut) != noErr) {
        UnregisterEventHotKey(candidate);
        return 0;
    }
    shortcut = candidate;
    activeID = key.id;
    activeChoice = choice;
    return 1;
}

void INShortcutsStop(void) { INSetShortcut(0); }
