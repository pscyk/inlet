#import "Media.h"
extern NSString *INCalendarText(int index, int field);
extern NSString *INOutputName(void);

static NSArray<NSString *> *dates;
static NSInteger day, monthLength, weekday;
static NSString *format(NSDate *now, NSString *pattern) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = pattern;
    return [formatter stringFromDate:now];
}
void INLocalTime(void) {
    static NSInteger previousMinute = -1;
    NSDate *now = NSDate.date;
    NSInteger minute = (NSInteger)(now.timeIntervalSince1970/60);
    if (minute == previousMinute) return;
    previousMinute = minute;
    NSCalendar *cal = NSCalendar.currentCalendar;
    day = [cal component:NSCalendarUnitDay fromDate:now];
    monthLength = [cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:now].length;
    weekday = ([cal component:NSCalendarUnitWeekday fromDate:now] + 35 - day) % 7;
    BOOL twentyFour = ![[NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:NSLocale.currentLocale] containsString:@"a"];
    dates = @[format(now, twentyFour ? @"HH:mm" : @"h:mm"), twentyFour ? @"" : format(now,@"a").uppercaseString,
        format(now,@"EEEE, MMMM d"), format(now,@"MMMM yyyy"), format(now,@"EEE").uppercaseString,format(now,@"d")];
}
int INDatePart(int key) { return (int)(key == 0 ? day : (key == 1 ? monthLength : weekday)); }
uint64_t INRead(int key, int index, void *out, size_t capacity) {
    NSString *value = @"";
    if (key < 6) value = dates[key];
    else if (key < 9) value = INMediaText(key-6);
    else if (key == 9) value = INOutputName();
    else value = INCalendarText(index,key-10);
    NSUInteger count = 0;
    [value getBytes:out maxLength:capacity usedLength:&count encoding:NSUTF8StringEncoding options:0
        range:NSMakeRange(0,value.length) remainingRange:NULL];
    return count;
}
