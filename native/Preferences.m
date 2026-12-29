#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// The JSON format includes only portable options. Login items and system
// permissions always require a separate, explicit action on this Mac.
static NSDictionary<NSString *, NSNumber *> *limits(void) {
    static NSDictionary *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @{
            @"accent": @5, @"landscape": @3, @"idle": @3, @"hover": @3,
            @"collapseDelay": @2, @"defaultPage": @4, @"screen": @1,
            @"reduceMotion": @1, @"disableScroll": @1, @"disableSwipe": @1,
            @"hideVolume": @1, @"hideBrightness": @1, @"hidePower": @1,
            @"hideCapsLock": @1, @"hideTracks": @1, @"muteTimer": @1,
            @"disableHaptics": @1, @"hideDevices": @1, @"musicBackdrop": @2
        };
    });
    return keys;
}

// These actions affect another app, reveal a calendar title or reserve a
// system shortcut. Only an explicit local choice may enable them, never a
// profile import. Keep the version 2 portable format backward compatible.
static NSNumber *localLimit(NSString *key) {
    if ([key isEqual:@"upcomingEvent"] || [key isEqual:@"compactSkip"] ||
        [key isEqual:@"keyboardShortcut"] || [key isEqual:@"tipDismissed"]) return @1;
    return limits()[key];
}

static BOOL validInteger(NSNumber *number, NSNumber *maximum) {
    return maximum && [number isKindOfClass:NSNumber.class]
        && CFGetTypeID((__bridge CFTypeRef)number) == CFNumberGetTypeID()
        && !CFNumberIsFloatType((__bridge CFNumberRef)number)
        && [number compare:@0] != NSOrderedAscending && [number compare:maximum] != NSOrderedDescending;
}

static NSString *settingName(const void *key, size_t length) {
    if (!key || !length || length > 64) return nil;
    return [[NSString alloc] initWithBytes:key length:length encoding:NSUTF8StringEncoding];
}

int INSetting(const void *key, size_t length, int fallback) {
    NSString *name = settingName(key, length);
    if (!name || !localLimit(name)) return fallback;
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:name];
    return validInteger(value, localLimit(name)) ? value.intValue : fallback;
}

void INSetSetting(const void *key, size_t length, int value) {
    NSString *name = settingName(key, length);
    if (name && validInteger(@(value), localLimit(name)))
        [NSUserDefaults.standardUserDefaults setInteger:value forKey:name];
}

static NSData *settingsData(void) {
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    for (NSString *key in limits()) {
        const char *bytes = key.UTF8String;
        options[key] = @(INSetting(bytes, strlen(bytes), 0));
    }
    return [NSJSONSerialization dataWithJSONObject:@{@"version": @2, @"settings": options}
        options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
}

static BOOL applySettings(NSData *data) {
    if (!data.length || data.length > 65536) return NO;
    NSDictionary *file = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![file isKindOfClass:NSDictionary.class] || file.count != 2 ||
        !validInteger(file[@"version"], @2) || [file[@"version"] intValue] < 1) return NO;
    NSDictionary *options = file[@"settings"];
    if (![options isKindOfClass:NSDictionary.class]) return NO;
    if ([file[@"version"] intValue] == 1) {
        if (options[@"musicBackdrop"]) return NO;
        NSMutableDictionary *upgraded = options.mutableCopy;
        upgraded[@"musicBackdrop"] = @0;
        options = upgraded;
    }
    if (options.count != limits().count) return NO;
    // Validate the complete snapshot before changing any stored value.
    for (NSString *key in options) if (!validInteger(options[key], limits()[key])) return NO;
    for (NSString *key in options) {
        [NSUserDefaults.standardUserDefaults setInteger:[options[key] intValue] forKey:key];
    }
    return YES;
}

static BOOL transferSettings(BOOL importing) {
    NSRunningApplication *previous = NSWorkspace.sharedWorkspace.frontmostApplication;
    [NSApp activate];
    NSSavePanel *panel = importing ? NSOpenPanel.openPanel : NSSavePanel.savePanel;
    panel.level = NSStatusWindowLevel + 4;
    panel.allowedContentTypes = @[UTTypeJSON];
    panel.allowsOtherFileTypes = NO;
    panel.title = importing ? @"Import Inlet Settings" : @"Export Inlet Settings";
    panel.prompt = importing ? @"Import" : @"Export";
    if (!importing) panel.nameFieldStringValue = @"Inlet Settings.json";
    BOOL success = NO;
    if ([panel runModal] == NSModalResponseOK) {
        NSURL *url = panel.URL;
        if ([url.pathExtension.lowercaseString isEqual:@"json"]) {
            if (importing) {
                NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
                NSData *data = [file readDataUpToLength:65537 error:nil];
                [file closeAndReturnError:nil];
                success = applySettings(data);
            } else {
                success = [settingsData() writeToURL:url options:NSDataWritingAtomic error:nil];
            }
        }
        if (!success) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = importing ? @"Couldn’t import settings" : @"Couldn’t export settings";
            alert.informativeText = importing
                ? @"Choose a valid JSON file exported by Inlet. Your settings haven’t changed."
                : @"Choose a writable location and use a .json filename.";
            alert.window.level = panel.level;
            [alert runModal];
        }
    }
    if (previous && !previous.terminated && ![previous isEqual:NSRunningApplication.currentApplication]) {
        [NSApp yieldActivationToApplication:previous];
        [previous activateWithOptions:0];
    }
    return success;
}

int INExportSettings(void) { return transferSettings(NO); }
int INImportSettings(void) { return transferSettings(YES); }

static BOOL installed(NSURL *url) {
    NSString *path = url.URLByResolvingSymlinksInPath.path;
    return [path.pathExtension.lowercaseString isEqual:@"app"] &&
        ([path hasPrefix:@"/Applications/"] ||
         [path hasPrefix:[NSHomeDirectory() stringByAppendingString:@"/Applications/"]]);
}

enum { Off, On, NeedsApproval, Busy, Failed, NotInstalled };
static int login;
static NSTimeInterval nextLoginCheck;

static int loginState(SMAppService *service) {
    switch (service.status) {
        case SMAppServiceStatusNotRegistered: return Off;
        case SMAppServiceStatusEnabled: return On;
        case SMAppServiceStatusRequiresApproval: return NeedsApproval;
        default: return Failed;
    }
}

int INLoginStatus(void) {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (login != Busy && now >= nextLoginCheck) {
        nextLoginCheck = now + 1;
        login = installed(NSBundle.mainBundle.bundleURL) ? loginState(SMAppService.mainAppService) : NotInstalled;
    }
    return login;
}

void INLoginToggle(void) {
    nextLoginCheck = 0;
    int state = INLoginStatus();
    if (state == NotInstalled || state == Busy) return;
    if (state == NeedsApproval) {
        [SMAppService openSystemSettingsLoginItems];
        return;
    }
    login = Busy;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SMAppService *service = SMAppService.mainAppService;
        BOOL ok = state == On ? [service unregisterAndReturnError:nil] : [service registerAndReturnError:nil];
        int after = loginState(service);
        dispatch_async(dispatch_get_main_queue(), ^{
            login = ok || after == NeedsApproval ? after : Failed;
            nextLoginCheck = NSProcessInfo.processInfo.systemUptime + (login == Failed ? 5 : 1);
            if (login == NeedsApproval) [SMAppService openSystemSettingsLoginItems];
        });
    });
}
