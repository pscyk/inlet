// One phase per process. Never touch the user's app domain or real login service.
#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <assert.h>

static NSUserDefaults *suite;
@interface FixturePreferences : NSObject
@end
@implementation FixturePreferences
+ (NSUserDefaults *)standardUserDefaults { return suite; }
@end
#define NSUserDefaults FixturePreferences
#import "../native/Preferences.m"
#undef NSUserDefaults

static void checkProfile(NSString *profile) {
    NSString *path = [NSString stringWithFormat:@"../profiles/%@.json", profile];
    NSDictionary *expected = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path]
        options:0 error:nil];
    NSDictionary *result = [NSJSONSerialization JSONObjectWithData:settingsData() options:0 error:nil];
    assert([result isEqual:expected]);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 3 && getenv("CFFIXED_USER_HOME"));
        NSString *domain = @(argv[1]), *phase = @(argv[2]);
        assert([domain hasPrefix:@"Inlet.TestRelaunch."]);
        suite = [[NSUserDefaults alloc] initWithSuiteName:domain];
        if ([phase isEqual:@"first"]) {
            checkProfile(@"Dusk");
            [suite setObject:@"fixture@example.com" forKey:@"googleCalendarAccount"];
            assert(applySettings([NSData dataWithContentsOfFile:@"../profiles/Quiet.json"]));
        } else if ([phase isEqual:@"again"]) {
            checkProfile(@"Quiet");
            assert(!applySettings([@"{}" dataUsingEncoding:NSUTF8StringEncoding]));
            checkProfile(@"Quiet");
            // The confirmed reset writes zero to each portable key.
            for (NSString *key in limits()) INSetSetting(key.UTF8String, key.length, 0);
        } else {
            assert([phase isEqual:@"reset"]);
            checkProfile(@"Dusk");
            assert([[suite stringForKey:@"googleCalendarAccount"] isEqual:@"fixture@example.com"]);
            [suite removePersistentDomainForName:domain];
            puts("PASS: defaults, imported settings, invalid imports and reset across fresh processes");
        }
        assert([suite synchronize]);
    }
}
