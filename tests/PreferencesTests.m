// Run with tests/run-native.sh. The app's defaults domain and the Mac's
// login items are never used. No dialogs or System Settings windows open.
#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <assert.h>

static NSUserDefaults *suite;
@interface TestDefaults : NSObject
@end
@implementation TestDefaults
+ (NSUserDefaults *)standardUserDefaults { return suite; }
@end

static NSURL *testURL;
@interface TestBundle : NSObject
@end
@implementation TestBundle
+ (TestBundle *)mainBundle { return [TestBundle new]; }
- (NSURL *)bundleURL { return testURL; }
@end

static int toggles, settingsVisits;
static SMAppServiceStatus simulated = SMAppServiceStatusNotRegistered;
static BOOL refuse;
@interface TestService : NSObject
@end
@implementation TestService
+ (TestService *)mainAppService { return [TestService new]; }
+ (void)openSystemSettingsLoginItems { settingsVisits++; }
- (SMAppServiceStatus)status { return simulated; }
- (BOOL)registerAndReturnError:(__unused NSError **)error {
    toggles++;
    if (refuse) return NO;
    simulated = SMAppServiceStatusEnabled;
    return YES;
}
- (BOOL)unregisterAndReturnError:(__unused NSError **)error {
    toggles++;
    simulated = SMAppServiceStatusNotRegistered;
    return YES;
}
@end

// Compile the actual bridge against the doubles, including its file parser.
// The test executable has no need to link ServiceManagement.
#define NSUserDefaults TestDefaults
#define SMAppService TestService
#define NSBundle TestBundle
#import "../native/Preferences.m"
#undef NSUserDefaults
#undef SMAppService
#undef NSBundle

static void waitForStatus(int expected) {
    assert(INLoginStatus() == 3);
    for (int i = 0; i < 150 && INLoginStatus() == 3; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
    assert(INLoginStatus() == expected);
}

static void testLogin(void) {
    testURL = [NSURL fileURLWithPath:@"/Applications-Other/Inlet.app"];
    assert(INLoginStatus() == 5);
    INLoginToggle();
    assert(!toggles && !settingsVisits);

    testURL = [NSURL fileURLWithPath:@"/Applications/Inlet.app"];
    INLoginToggle();
    INLoginToggle(); // Ignore a second click during registration.
    waitForStatus(1);
    INLoginToggle();
    waitForStatus(0);
    assert(toggles == 2 && !settingsVisits);

    simulated = SMAppServiceStatusRequiresApproval;
    INLoginToggle();
    assert(INLoginStatus() == 2 && toggles == 2 && settingsVisits == 1);
    simulated = SMAppServiceStatusNotRegistered;
    refuse = YES;
    INLoginToggle();
    waitForStatus(4);
}

static NSData *json(id object) {
    return [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
}

static void testSnapshots(void) {
    assert(limits().count == 19);
    assert(INSetting("accent", 6, 99) == 99);
    NSData *empty = settingsData();
    for (NSString *name in @[@"upcomingEvent", @"compactSkip", @"keyboardShortcut", @"tipDismissed"]) {
        assert(INSetting(name.UTF8String,name.length,0) == 0);
        INSetSetting(name.UTF8String,name.length,1);
        assert(INSetting(name.UTF8String,name.length,0) == 1);
        assert([settingsData() isEqual:empty]);
        assert(applySettings(empty));
        assert(INSetting(name.UTF8String,name.length,0) == 1);
        INSetSetting(name.UTF8String,name.length,2);
        assert(INSetting(name.UTF8String,name.length,0) == 1);
    }
    INSetSetting("accent", 6, 5);
    INSetSetting("accent", 6, 6);
    INSetSetting("hidePower", 9, 1);
    INSetSetting("unknown", 7, 1);
    INSetSetting(NULL, 0, 1);
    INSetSetting("\xff", 1, 1);
    assert(INSetting("accent", 6, 0) == 5 && INSetting("hidePower", 9, 0) == 1);
    assert(![suite objectForKey:@"unknown"]);

    for (NSString *key in limits()) {
        const char *bytes = key.UTF8String;
        int maximum = limits()[key].intValue;
        INSetSetting(bytes, strlen(bytes), maximum);
        assert(INSetting(bytes, strlen(bytes), -1) == maximum);
    }
    NSData *original = settingsData();
    assert(applySettings(empty) && [settingsData() isEqual:empty]);
    assert(applySettings(original) && [settingsData() isEqual:original]);

    NSMutableDictionary *config = [NSJSONSerialization JSONObjectWithData:empty
        options:NSJSONReadingMutableContainers error:nil];
    NSMutableDictionary *options = config[@"settings"];
    for (id bad in @[@(-1), @6, @NO, @YES, @"1", NSNull.null, @[], @{}, @(UINT64_MAX), @1.25]) {
        options[@"accent"] = bad;
        assert(!applySettings(json(config)) && [settingsData() isEqual:original]);
    }
    // Inject raw numeric syntax so JSON writing cannot normalize 1.0 into 1.
    options[@"accent"] = @"placeholder";
    NSString *raw = [[NSString alloc] initWithData:json(config) encoding:NSUTF8StringEncoding];
    for (NSString *literal in @[@"1.0", @"2e0", @"999999999999999999999999999999999999999"]) {
        NSString *changed = [raw stringByReplacingOccurrencesOfString:@"\"placeholder\"" withString:literal];
        assert(![changed isEqual:raw] && !applySettings([changed dataUsingEncoding:NSUTF8StringEncoding]));
    }
    options[@"accent"] = @0;
    options[@"login"] = @1;
    assert(!applySettings(json(config)));
    [options removeObjectForKey:@"accent"];
    assert(!applySettings(json(config)));
    [options removeObjectForKey:@"login"];
    assert(!applySettings(json(config)));
    options[@"accent"] = @0;
    config[@"version"] = @3;
    assert(!applySettings(json(config)));
    config[@"version"] = @1;
    assert(!applySettings(json(config)));
    [options removeObjectForKey:@"musicBackdrop"];
    assert(applySettings(json(config)) && INSetting("musicBackdrop", 13, -1) == 0);
    assert(applySettings(original));
    config[@"version"] = @YES;
    assert(!applySettings(json(config)));
    assert(!applySettings(json(@[])) && !applySettings(json(@{})));
    assert(!applySettings([@"{" dataUsingEncoding:NSUTF8StringEncoding]));
    assert(!applySettings([NSMutableData dataWithLength:65537]) && !applySettings(nil));
    assert([settingsData() isEqual:original]);
}

int main(void) {
    @autoreleasepool {
        NSString *domain = [@"Inlet.Tests." stringByAppendingString:NSUUID.UUID.UUIDString];
        suite = [[NSUserDefaults alloc] initWithSuiteName:domain];
        testSnapshots();
        for (NSString *file in @[@"Dusk", @"Quiet", @"Tide"]) {
            NSString *path = [NSString stringWithFormat:@"../profiles/%@.json", file];
            assert(applySettings([NSData dataWithContentsOfFile:path]));
        }
        [suite removePersistentDomainForName:domain];
        testLogin();
        puts("PASS: preference storage, JSON round trips, invalid imports and simulated login changes");
    }
}
