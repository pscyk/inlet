#import <Foundation/Foundation.h>

// ABI of TimerRecord in timer.blood. One defaults entry keeps a whole session
// together and separate from exported settings.
typedef struct { double base, length, left, end; } INTimerRecord;
static NSString *const timerKey = @"timerSession.v1";

double INWallTime(void) { return NSDate.date.timeIntervalSince1970; }

void INTimerLoad(INTimerRecord *out) {
    *out = (INTimerRecord){0};
    id session = [NSUserDefaults.standardUserDefaults objectForKey:timerKey];
    if (![session isKindOfClass:NSDictionary.class]) return;
    for (NSString *key in @[@"base", @"length", @"left", @"end"]) {
        NSNumber *number = session[key];
        if (!number || CFGetTypeID((__bridge CFTypeRef)number) != CFNumberGetTypeID() ||
            !isfinite(number.doubleValue)) return;
    }
    *out = (INTimerRecord){ [session[@"base"] doubleValue], [session[@"length"] doubleValue],
                            [session[@"left"] doubleValue], [session[@"end"] doubleValue] };
}

void INTimerSave(const INTimerRecord *record) {
    [NSUserDefaults.standardUserDefaults setObject:@{
        @"base": @(record->base), @"length": @(record->length),
        @"left": @(record->left), @"end": @(record->end)
    } forKey:timerKey];
}

uint64_t INTimerEnd(double seconds, void *out, size_t capacity) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    NSString *time = [NSDateFormatter localizedStringFromDate:end dateStyle:NSDateFormatterNoStyle
                                                   timeStyle:NSDateFormatterShortStyle];
    NSUInteger used = 0;
    [time getBytes:out maxLength:capacity usedLength:&used encoding:NSUTF8StringEncoding options:0
             range:NSMakeRange(0, time.length) remainingRange:NULL];
    return used;
}
