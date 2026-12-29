// Use only an in-memory property list. Never touch app defaults or a timer.
#import <Foundation/Foundation.h>
#include <assert.h>

@interface TimerDefaults : NSObject
@end
@implementation TimerDefaults
+ (NSMutableDictionary *)standardUserDefaults {
    static NSMutableDictionary *store;
    if (!store) store = [NSMutableDictionary dictionary];
    return store;
}
@end
#define NSUserDefaults TimerDefaults
#import "../native/Timer.m"
#undef NSUserDefaults

int main(void) {
    @autoreleasepool {
        INTimerRecord out = {1, 2, 3, 4};
        INTimerLoad(&out);
        assert(out.base == 0 && out.end == 0);
        INTimerRecord record = {600, 900, 430.25, 1700000123.25};
        INTimerSave(&record);
        NSMutableDictionary *prefs = TimerDefaults.standardUserDefaults;
        assert(prefs.count == 1);
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs[timerKey]
            format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        prefs[timerKey] = [NSPropertyListSerialization propertyListWithData:data
            options:NSPropertyListImmutable format:NULL error:nil];
        INTimerLoad(&out);
        assert(out.base == record.base && out.length == record.length);
        assert(out.left == record.left && out.end == record.end);
        for (id invalid in @[@"bad data", @{}, @{@"base": @600},
                @{@"base": @600, @"length": @600, @"left": @YES, @"end": @0},
                @{@"base": @600, @"length": @600, @"left": @(NAN), @"end": @0}]) {
            prefs[timerKey] = invalid;
            INTimerLoad(&out);
            assert(out.base == 0 && out.length == 0 && out.left == 0 && out.end == 0);
        }
        char buffer[96];
        uint64_t count = INTimerEnd(60, buffer, sizeof(buffer));
        assert(count > 0 && count <= sizeof(buffer));
        assert([[NSString alloc] initWithBytes:buffer length:count encoding:NSUTF8StringEncoding]);
        puts("PASS: timer record round trip, invalid storage, local end time");
    }
}
