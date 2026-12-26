#import <AppKit/AppKit.h>
#import <EventKit/EventKit.h>

// Keep EventKit objects on the serial worker. Only today's read-only display
// data crosses to the main thread. No calendar content is written to disk.
@interface INAppointment : NSObject
@property(copy) NSString *title, *time, *identifier;
@property(copy) NSDate *start, *end;
@property BOOL allDay;
@end
@implementation INAppointment
@end

enum { Unrequested, Denied, Loading, Ready };
static int status;
static BOOL requesting, fetching;
static NSDate *nextRead;
static NSArray<INAppointment *> *rows;
static EKEventStore *store;

static dispatch_queue_t calendarQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("inlet.calendar", DISPATCH_QUEUE_SERIAL);
        for (NSString *notification in @[EKEventStoreChangedNotification, NSSystemTimeZoneDidChangeNotification,
                                         NSCalendarDayChangedNotification, NSCurrentLocaleDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:notification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                    nextRead = nil;
                }];
        }
    });
    return queue;
}

static BOOL declined(EKEvent *event) {
    for (EKParticipant *person in event.attendees) {
        if (person.isCurrentUser && person.participantStatus == EKParticipantStatusDeclined) return YES;
    }
    return NO;
}

static NSArray<INAppointment *> *appointments(NSArray<EKEvent *> *events, NSDate *now, NSDate *tomorrow,
                                               NSTimeZone *zone) {
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.timeStyle = NSDateFormatterShortStyle;
    clock.timeZone = zone;
    NSMutableArray<INAppointment *> *result = [NSMutableArray array];
    for (EKEvent *event in events) {
        if (!event.startDate || !event.endDate || [event.startDate compare:tomorrow] != NSOrderedAscending
            || [event.endDate compare:now] != NSOrderedDescending || event.status == EKEventStatusCanceled
            || declined(event)) continue;
        INAppointment *row = [INAppointment new];
        row.start = event.startDate;
        row.end = event.endDate;
        row.allDay = event.isAllDay;
        row.time = row.allDay ? @"All day" : [clock stringFromDate:row.start];
        row.title = event.title.length ? event.title : @"Untitled event";
        row.identifier = event.calendarItemIdentifier;
        [result addObject:row];
    }
    [result sortUsingComparator:^NSComparisonResult(INAppointment *a, INAppointment *b) {
        NSComparisonResult order = [a.start compare:b.start];
        return order == NSOrderedSame ? [a.title localizedStandardCompare:b.title] : order;
    }];
    return result.copy;
}

static EKAuthorizationStatus permission(void) {
    return [EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent];
}

static void clearCalendar(EKAuthorizationStatus access) {
    status = access == EKAuthorizationStatusNotDetermined ? Unrequested : Denied;
    rows = nil;
    nextRead = nil;
}

// The pane can be reopened between refreshes, or while a query is pending.
// Recheck permission before releasing any cached titles, times or event IDs.
static BOOL hasAccess(void) {
    EKAuthorizationStatus access = permission();
    if (access == EKAuthorizationStatusFullAccess) return YES;
    clearCalendar(access);
    return NO;
}

void INCalendarRefresh(void) {
    if (requesting || !hasAccess() || fetching || nextRead.timeIntervalSinceNow > 0) return;
    fetching = YES;
    if (!rows) status = Loading;
    nextRead = [NSDate dateWithTimeIntervalSinceNow:60];
    dispatch_async(calendarQueue(), ^{
        @autoreleasepool {
            if (!store) store = [EKEventStore new];
            NSCalendar *calendar = NSCalendar.currentCalendar;
            NSDate *now = NSDate.date;
            NSDate *tomorrow = [calendar dateByAddingUnit:NSCalendarUnitDay value:1
                                                   toDate:[calendar startOfDayForDate:now] options:0];
            NSPredicate *query = [store predicateForEventsWithStartDate:now endDate:tomorrow calendars:nil];
            NSArray *found = appointments([store eventsMatchingPredicate:query], now, tomorrow, calendar.timeZone);
            dispatch_async(dispatch_get_main_queue(), ^{
                fetching = NO;
                if (!hasAccess()) return;
                rows = found;
                status = Ready;
                nextRead = [nextRead earlierDate:tomorrow];
                for (INAppointment *row in rows) nextRead = [nextRead earlierDate:row.end];
            });
        }
    });
}

void INCalendarConnect(void) {
    if (requesting || fetching) return;
    EKAuthorizationStatus access = permission();
    if (access == EKAuthorizationStatusFullAccess) {
        INCalendarRefresh();
        return;
    }
    clearCalendar(access);
    if (access == EKAuthorizationStatusDenied || access == EKAuthorizationStatusRestricted) {
        if (access == EKAuthorizationStatusDenied) {
            [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
                @"x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"]];
        }
        return;
    }
    // EventKit requires full access for reading. Write-only cannot list events.
    requesting = YES;
    status = Loading;
    dispatch_async(calendarQueue(), ^{
        if (!store) store = [EKEventStore new];
        [store requestFullAccessToEventsWithCompletion:^(__unused BOOL granted, __unused NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                requesting = NO;
                INCalendarRefresh();
            });
        }];
    });
}

int INCalendarStatus(void) {
    if (rows) hasAccess();
    return status;
}
int INCalendarCount(void) { return rows && hasAccess() ? (int)rows.count : 0; }
static INAppointment *appointment(int index) {
    return index >= 0 && index < INCalendarCount() ? rows[index] : nil;
}
NSString *INCalendarText(int index, int field) {
    INAppointment *row = appointment(index);
    return (field == 0 ? row.title : field == 1 ? row.time : nil) ?: @"";
}
double INCalendarSoon(int index) {
    INAppointment *row = appointment(index);
    return !row || row.allDay ? -1 : row.start.timeIntervalSinceNow;
}

// Calendar's event URL takes the occurrence in UTC and the calendar item ID.
static NSURL *eventLink(INAppointment *row) {
    if (!row.identifier.length) return nil;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat = @"yyyyMMdd'T'HHmmss'Z'";
    NSString *escaped = [row.identifier stringByAddingPercentEncodingWithAllowedCharacters:
                         NSCharacterSet.alphanumericCharacterSet];
    return [NSURL URLWithString:[NSString stringWithFormat:@"ical://ekevent/%@/%@?method=show&options=more",
             [formatter stringFromDate:row.start], escaped]];
}

void INCalendarOpen(int index) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *app = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.iCal"];
    if (!app) return;
    NSURL *link = eventLink(appointment(index));
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    if (link) {
        [workspace openURLs:@[link] withApplicationAtURL:app configuration:config
            completionHandler:^(__unused NSRunningApplication *instance, NSError *error) {
                if (error) [workspace openApplicationAtURL:app configuration:config completionHandler:nil];
            }];
    } else {
        [workspace openApplicationAtURL:app configuration:config completionHandler:nil];
    }
}
