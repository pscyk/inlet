#import <AppKit/AppKit.h>
#import <EventKit/EventKit.h>

// Google handles sign-in through Internet Accounts. Inlet retains only a
// local address and a pair of EventKit IDs. No credentials or event cache
// are included in settings exports or written to disk by the app.
@interface INAppointment : NSObject
@property(copy) NSString *title, *time, *identifier;
@property(copy) NSDate *start, *end;
@property BOOL allDay;
@end
@implementation INAppointment
@end

enum { Unrequested, Denied, Loading, Ready, Missing, Unlinked, Snapshot };
static NSString *const addressKey = @"googleCalendarAccount";
static NSString *const bindingKey = @"googleCalendarBinding";
static NSUInteger revision;
static NSString *account(void) {
    return [NSUserDefaults.standardUserDefaults stringForKey:addressKey] ?: @"";
}

// No fallback to the Mac's default calendar, even after a sync reset.
// Do not construct an event predicate at all until one calendar matches.
static EKCalendar *linkedCalendar(NSArray<EKCalendar *> *calendars, NSString *address,
                                  NSString *calendarID, NSString *sourceID) {
    if (!address.length || (calendarID.length > 0) != (sourceID.length > 0)) return nil;
    EKCalendar *match = nil;
    for (EKCalendar *c in calendars) {
        EKSource *source = c.source;
        if (c.type != EKCalendarTypeCalDAV || source.sourceType != EKSourceTypeCalDAV ||
            c.isSubscribed || source.isDelegate || !source.sourceIdentifier.length ||
            !c.calendarIdentifier.length || !c.title.length || !source.title.length ||
            [c.title caseInsensitiveCompare:address] != NSOrderedSame) continue;
        NSString *owner = source.title.lowercaseString;
        if (![owner isEqual:@"google"] && ![owner isEqual:@"gmail"] &&
            ![owner isEqual:address.lowercaseString]) continue;
        if (calendarID.length && (![calendarID isEqual:c.calendarIdentifier] ||
            ![sourceID isEqual:source.sourceIdentifier])) continue;
        if (match) return nil;
        match = c;
    }
    return match;
}

static int status;
static BOOL requesting, fetching;
static NSDate *nextRead;
static NSArray<INAppointment *> *rows;
static EKEventStore *store;
static NSArray<INAppointment *> *snapshot;
static NSDate *captured;
static NSString *snapshotAccount;

// A local importer can provide a single explicit, short-lived agenda via
// stdin. The pipe contains no credentials. Never persist it, refresh it
// silently, or treat a previous snapshot as an authenticated sync.
static void discardSnapshot(void) {
    snapshot = nil;
    captured = nil;
    snapshotAccount = nil;
}

static void loadSnapshot(NSData *data, NSString *address, NSDate *now) {
    if (!data.length || data.length > 65536 || !address.length) return;
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![d isKindOfClass:NSDictionary.class] || ![d[@"account"] isEqual:address] ||
        ![d[@"captured"] isKindOfClass:NSNumber.class] ||
        ![d[@"events"] isKindOfClass:NSArray.class] || [d[@"events"] count] > 100) return;
    NSDate *stamp = [NSDate dateWithTimeIntervalSince1970:[d[@"captured"] doubleValue]];
    double age = [now timeIntervalSinceDate:stamp];
    if (!isfinite(age) || age < -60 || age >= 86400) return;
    NSDate *until = [NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitDay value:7
        toDate:[NSCalendar.currentCalendar startOfDayForDate:now] options:0];
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.timeStyle = NSDateFormatterShortStyle;
    NSMutableArray<INAppointment *> *list = [NSMutableArray array];
    for (NSDictionary *item in d[@"events"]) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"title"] isKindOfClass:NSString.class] ||
            ![item[@"start"] isKindOfClass:NSNumber.class] || ![item[@"end"] isKindOfClass:NSNumber.class]) return;
        double a = [item[@"start"] doubleValue], b = [item[@"end"] doubleValue];
        if (!isfinite(a) || !isfinite(b) || a >= b || a < 0 || b > 253402300799.0) return;
        if (a >= until.timeIntervalSince1970 || b <= now.timeIntervalSince1970) continue;
        INAppointment *entry = [INAppointment new];
        entry.title = [item[@"title"] length] ? item[@"title"] : @"Untitled event";
        entry.start = [NSDate dateWithTimeIntervalSince1970:a];
        entry.end = [NSDate dateWithTimeIntervalSince1970:b];
        entry.allDay = [item[@"allDay"] isEqual:@YES];
        entry.time = entry.allDay ? @"All day" : [clock stringFromDate:entry.start];
        [list addObject:entry];
    }
    [list sortUsingComparator:^NSComparisonResult(INAppointment *a, INAppointment *b) {
        return [a.start compare:b.start];
    }];
    captured = stamp;
    snapshotAccount = address.copy;
    snapshot = list.copy;
}

void INCalendarImport(void) {
    NSData *data = [NSFileHandle.fileHandleWithStandardInput readDataUpToLength:65537 error:nil];
    loadSnapshot(data,account(),NSDate.date);
}

static BOOL hasSnapshot(void) {
    if (snapshot && (captured.timeIntervalSinceNow <= -86400 || ![account() isEqual:snapshotAccount]))
        discardSnapshot();
    return snapshot != nil;
}

static dispatch_queue_t calendarQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("inlet.calendar", DISPATCH_QUEUE_SERIAL);
        for (NSString *notification in @[EKEventStoreChangedNotification, NSSystemTimeZoneDidChangeNotification,
                                         NSCalendarDayChangedNotification, NSCurrentLocaleDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:notification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                    revision++;
                    rows = nil;
                    status = Loading;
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
    if (rows || fetching) revision++;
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
    NSString *address = account();
    if (!address.length) { status = Unlinked; rows = nil; return; }
    if (requesting || !hasAccess() || fetching || nextRead.timeIntervalSinceNow > 0) return;
    NSDictionary *bound = [NSUserDefaults.standardUserDefaults dictionaryForKey:bindingKey];
    NSUInteger token = revision;
    fetching = YES;
    if (!rows) status = Loading;
    dispatch_async(calendarQueue(), ^{
        @autoreleasepool {
            if (!store) store = [EKEventStore new];
            EKCalendar *selected = linkedCalendar([store calendarsForEntityType:EKEntityTypeEvent],
                address, bound[@"calendarID"], bound[@"sourceID"]);
            NSCalendar *calendar = NSCalendar.currentCalendar;
            NSDate *now = NSDate.date;
            NSDate *today = [calendar startOfDayForDate:now];
            NSDate *until = [calendar dateByAddingUnit:NSCalendarUnitDay value:7 toDate:today options:0];
            NSDate *midnight = [calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:today options:0];
            NSArray *found = nil;
            NSDictionary *binding = nil;
            if (selected) {
                binding = @{@"calendarID":selected.calendarIdentifier,
                            @"sourceID":selected.source.sourceIdentifier};
                NSPredicate *query = [store predicateForEventsWithStartDate:now endDate:until
                    calendars:@[selected]];
                found = appointments([store eventsMatchingPredicate:query],now,until,calendar.timeZone);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                fetching = NO;
                if (token != revision || ![account() isEqual:address] || !hasAccess()) return;
                if (binding && ![binding isEqual:bound])
                    [NSUserDefaults.standardUserDefaults setObject:binding forKey:bindingKey];
                rows = found;
                if (binding) discardSnapshot();
                status = binding ? Ready : Missing;
                nextRead = [[now dateByAddingTimeInterval:binding ? 60 : 5] earlierDate:midnight];
                for (INAppointment *row in rows) nextRead = [nextRead earlierDate:row.end];
            });
        }
    });
}

static void accountsPane(void) {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"]];
}

void INCalendarChoose(void) {
    NSRunningApplication *previous = NSWorkspace.sharedWorkspace.frontmostApplication;
    [NSApp activate];
    NSAlert *prompt = [NSAlert new];
    prompt.messageText = @"Choose a calendar";
    prompt.informativeText = @"Use the address of your primary calendar. Turn on Calendars for that account in System Settings → Internet Accounts. Inlet only reads upcoming events from the matching calendar.";
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 310, 26)];
    field.placeholderString = @"Account email";
    field.stringValue = account();
    prompt.accessoryView = field;
    [prompt addButtonWithTitle:@"Use calendar"];
    [prompt addButtonWithTitle:@"Cancel"];
    [prompt addButtonWithTitle:@"Internet Accounts"];
    if (account().length) [prompt addButtonWithTitle:@"Disconnect"];
    prompt.window.initialFirstResponder = field;
    prompt.window.level = NSStatusWindowLevel + 4;
    NSInteger choice;
    NSString *address;
    do {
        choice = [prompt runModal];
        address = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (choice != NSAlertFirstButtonReturn) break;
        NSArray *parts = [address componentsSeparatedByString:@"@"];
        if (address.length <= 254 && parts.count == 2 && [parts.firstObject length] &&
            [parts.lastObject length] && [address rangeOfCharacterFromSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound) break;
        prompt.messageText = @"Enter a valid account email";
    } while (YES);
    if (choice == NSAlertThirdButtonReturn) { accountsPane(); return; }
    if (choice == NSAlertFirstButtonReturn || choice == NSAlertFirstButtonReturn + 3) {
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        if (choice == NSAlertFirstButtonReturn) [prefs setObject:address forKey:addressKey];
        else [prefs removeObjectForKey:addressKey];
        [prefs removeObjectForKey:bindingKey];
        discardSnapshot();
        revision++;
        rows = nil;
        nextRead = nil;
        INCalendarRefresh();
    }
    if (previous && !previous.terminated && ![previous isEqual:NSRunningApplication.currentApplication]) {
        [NSApp yieldActivationToApplication:previous];
        [previous activateWithOptions:0];
    }
}

void INCalendarConnect(void) {
    if (requesting || fetching) return;
    if (status == Missing) { accountsPane(); return; }
    if (!account().length) {
        INCalendarChoose();
        if (!account().length) return;
    }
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
    return status != Ready && hasSnapshot() ? Snapshot : status;
}
static NSArray<INAppointment *> *visibleRows(void) {
    if (INCalendarStatus() == Snapshot) {
        NSMutableArray *active = [NSMutableArray array];
        for (INAppointment *event in snapshot) if (event.end.timeIntervalSinceNow > 0) [active addObject:event];
        return active;
    }
    return rows;
}
// Only the selected, currently authorized live calendar can drive reminders.
// An imported snapshot may be obsolete and is never used for this purpose.
typedef struct { double start, seconds; } INUpcomingTime;

static INAppointment *nextTimedEvent(NSArray<INAppointment *> *events, NSDate *now) {
    for (INAppointment *entry in events) {
        if (entry.allDay) continue;
        double seconds = [entry.start timeIntervalSinceDate:now];
        if (seconds > 0 && seconds < 86400) return entry;
    }
    return nil;
}

static INAppointment *liveUpcoming(NSDate *now) {
    if (status != Ready || !rows.count || !account().length || !hasAccess()) return nil;
    return nextTimedEvent(rows, now);
}

void INUpcoming(INUpcomingTime *sample) {
    NSDate *now = NSDate.date;
    INAppointment *entry = liveUpcoming(now);
    *sample = (INUpcomingTime){entry.start.timeIntervalSince1970, [entry.start timeIntervalSinceDate:now]};
}

// The compact UI never asks for a title. Revalidate at draw time so a
// permission change or calendar refresh cannot leave stale text on Today.
uint64_t INUpcomingTitle(double start, void *out, size_t capacity) {
    INAppointment *entry = liveUpcoming(NSDate.date);
    if (!entry || entry.start.timeIntervalSince1970 != start) return 0;
    NSUInteger used = 0;
    [entry.title getBytes:out maxLength:capacity usedLength:&used encoding:NSUTF8StringEncoding options:0
                    range:NSMakeRange(0,entry.title.length) remainingRange:NULL];
    return used;
}

int INCalendarCount(void) { return (int)visibleRows().count; }
static INAppointment *appointment(int index) {
    NSArray *visible = visibleRows();
    return index >= 0 && index < (int)visible.count ? visible[index] : nil;
}
NSString *INCalendarText(int index, int field) {
    if (field == 2) return account();
    if (field == 3 && hasSnapshot()) {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.dateFormat = @"HH:mm";
        return [@"Snapshot  " stringByAppendingString:[formatter stringFromDate:captured]];
    }
    INAppointment *row = appointment(index);
    if (!row) return @"";
    if (field == 0) return row.title;
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSString *day = @"Today";
    if ([row.start compare:NSDate.date] != NSOrderedDescending && !row.allDay) day = @"Now";
    else if ([cal isDateInTomorrow:row.start]) day = @"Tomorrow";
    else if (![cal isDateInToday:row.start] && [row.start compare:NSDate.date] == NSOrderedDescending) {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.dateFormat = @"EEE d";
        day = [formatter stringFromDate:row.start];
    }
    return [NSString stringWithFormat:@"%@  ·  %@",day,row.time];
}

// An EventKit identifier is not a Google event ID. Use Google's date view
// with an account hint. Never send a title, attendee list or meeting URL.
static NSURL *googleDay(NSString *address, NSDate *day) {
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = NSTimeZone.localTimeZone;
    NSDateComponents *c = [cal components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay fromDate:day];
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://calendar.google.com"];
    url.path = [NSString stringWithFormat:@"/calendar/r/day/%ld/%ld/%ld",
        (long)c.year,(long)c.month,(long)c.day];
    if (address.length) {
        url.queryItems = @[[NSURLQueryItem queryItemWithName:@"authuser" value:address]];
        url.percentEncodedQuery = [url.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    }
    return url.URL;
}

void INCalendarOpen(int index) {
    INAppointment *row = appointment(index);
    if (index >= 0 && !row) return;
    [NSWorkspace.sharedWorkspace openURL:googleDay(account(),row.start ?: NSDate.date)];
}
