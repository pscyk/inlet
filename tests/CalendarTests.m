// Exercise the pure calendar helpers only. These in-memory objects implement
// the selectors used by the filters. No EventKit store or browser is opened.
#import <AppKit/AppKit.h>
#import <EventKit/EventKit.h>
static EKAuthorizationStatus simulatedPermission = EKAuthorizationStatusDenied;
static NSUserDefaults *fixtureDefaults;
@interface FixtureStore : EKEventStore
@end
@implementation FixtureStore
+ (EKAuthorizationStatus)authorizationStatusForEntityType:(__unused EKEntityType)type {
    return simulatedPermission;
}
@end
@interface NSUserDefaults (InletCalendarFixture)
@property(class, nonatomic, readonly) NSUserDefaults *inletFixtureDefaults;
@end
@implementation NSUserDefaults (InletCalendarFixture)
+ (NSUserDefaults *)inletFixtureDefaults { return fixtureDefaults; }
@end
#define EKEventStore FixtureStore
#define standardUserDefaults inletFixtureDefaults
#import "../native/Calendar.m"
#undef standardUserDefaults
#undef EKEventStore
#include <assert.h>

@interface TestSource : NSObject
@property(copy) NSString *title, *sourceIdentifier;
@property EKSourceType sourceType;
@property BOOL isDelegate;
@end
@implementation TestSource
@end

@interface TestCalendar : NSObject
@property(copy) NSString *title, *calendarIdentifier;
@property(strong) TestSource *source;
@property EKCalendarType type;
@property(getter=isSubscribed) BOOL subscribed;
@property BOOL allowsContentModifications;
@end
@implementation TestCalendar
@end

static NSString *const fixtureAddress = @"personal@example.com";

static TestCalendar *fixture(NSString *title, NSString *calendarID, NSString *sourceID) {
    TestCalendar *calendar = [TestCalendar new];
    calendar.title = title;
    calendar.calendarIdentifier = calendarID;
    calendar.type = EKCalendarTypeCalDAV;
    calendar.allowsContentModifications = YES;
    calendar.source = [TestSource new];
    calendar.source.sourceType = EKSourceTypeCalDAV;
    calendar.source.sourceIdentifier = sourceID;
    calendar.source.title = @"Google";
    return calendar;
}

static void testLinking(void) {
    TestCalendar *personal = fixture(fixtureAddress.uppercaseString, @"primary", @"home");
    TestCalendar *work = fixture(@"work@example.com", @"work-main", @"work");
    TestCalendar *shared = fixture(@"Shared", @"shared", @"home");
    NSArray *choices = @[work, shared, personal];
    assert(linkedCalendar(choices, fixtureAddress, nil, nil) == (id)personal);
    assert(linkedCalendar(choices, @"WORK@example.com", @"", @"") == (id)work);
    assert(!linkedCalendar(choices, @"", nil, nil));
    assert(!linkedCalendar(choices, @"sonal@example.com", nil, nil));
    assert(!linkedCalendar(@[], fixtureAddress, nil, nil));

    TestCalendar *duplicate = fixture(fixtureAddress, @"other", @"other-account");
    NSArray *ambiguous = @[duplicate, personal];
    assert(!linkedCalendar(ambiguous, fixtureAddress, nil, nil));
    assert(linkedCalendar(ambiguous, fixtureAddress, @"primary", @"home") == (id)personal);
    assert(!linkedCalendar(ambiguous, fixtureAddress, @"primary", @"other-account"));
    assert(!linkedCalendar(choices, fixtureAddress, @"primary", nil));
    assert(!linkedCalendar(choices, fixtureAddress, @"", @"home"));
    assert(!linkedCalendar(choices, fixtureAddress, @"old-id", @"home"));
    assert(!linkedCalendar(choices, fixtureAddress, @"primary", @"old-source"));
    assert(!linkedCalendar(choices, fixtureAddress, @"work-main", @"work"));
    assert(!linkedCalendar(choices, fixtureAddress, @"shared", @"home"));

    personal.source.title = @"Gmail";
    assert(linkedCalendar(choices, fixtureAddress, nil, nil) == (id)personal);
    personal.source.title = fixtureAddress;
    assert(linkedCalendar(choices, fixtureAddress, nil, nil) == (id)personal);
    personal.source.title = @"Google Workspace Mirror";
    assert(!linkedCalendar(choices, fixtureAddress, nil, nil));
    personal.source.title = @"Google";
    personal.subscribed = YES;
    assert(!linkedCalendar(choices, fixtureAddress, nil, nil));
    personal.subscribed = NO;
    personal.source.isDelegate = YES;
    assert(!linkedCalendar(choices, fixtureAddress, nil, nil));
    personal.source.isDelegate = NO;
    personal.type = EKCalendarTypeLocal;
    personal.source.sourceType = EKSourceTypeLocal;
    assert(!linkedCalendar(choices, fixtureAddress, nil, nil));
    assert(!linkedCalendar(@[(id)fixture(fixtureAddress, @"", @"home")], fixtureAddress, nil, nil));
    assert(!linkedCalendar(@[(id)fixture(fixtureAddress, @"primary", @"")], fixtureAddress, nil, nil));
}

@interface TestEvent : NSObject
@property(copy) NSString *title, *calendarItemIdentifier;
@property(copy) NSDate *startDate, *endDate;
@property(copy) NSArray *attendees;
@property EKEventStatus status;
@property(getter=isAllDay) BOOL allDay;
@end
@implementation TestEvent
@end

@interface TestGuest : NSObject
@property(getter=isCurrentUser) BOOL currentUser;
@property EKParticipantStatus participantStatus;
@end
@implementation TestGuest
@end

static TestEvent *event(NSString *title, NSDate *now, int start, int end) {
    TestEvent *item = [TestEvent new];
    item.title = title;
    item.startDate = [now dateByAddingTimeInterval:start];
    item.endDate = [now dateByAddingTimeInterval:end];
    item.calendarItemIdentifier = @"mock-id";
    return item;
}

static void testAppointments(void) {
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1700000000];
    NSDate *until = [now dateByAddingTimeInterval:3600];
    NSTimeZone *zone = [NSTimeZone timeZoneForSecondsFromGMT:20700];
    TestEvent *allDay = event(@"Holiday", now, -8000, 3600);
    allDay.allDay = YES;
    TestEvent *live = event(@"Current", now, -60, 60);
    TestEvent *later = event(@"Upcoming", now, 900, 5000);
    TestEvent *canceled = event(@"Canceled", now, 30, 60);
    canceled.status = EKEventStatusCanceled;
    TestEvent *declinedEvent = event(@"Declined", now, 400, 800);
    TestGuest *guest = [TestGuest new];
    guest.currentUser = YES;
    guest.participantStatus = EKParticipantStatusDeclined;
    declinedEvent.attendees = @[guest];
    NSArray *events = @[later, event(@"Past", now, -60, 0), allDay, canceled, live,
                        declinedEvent, event(@"Following day", now, 3600, 4000)];
    NSArray<INAppointment *> *result = appointments(events, now, until, zone);
    assert(result.count == 3);
    assert([result[0].title isEqual:@"Holiday"] && [result[0].time isEqual:@"All day"]);
    assert([result[1].title isEqual:@"Current"]);
    assert([result[2].title isEqual:@"Upcoming"]);
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.timeZone = zone;
    clock.timeStyle = NSDateFormatterShortStyle;
    assert([result[2].time isEqual:[clock stringFromDate:later.startDate]]);
    guest.currentUser = NO;
    assert(appointments(events, now, until, zone).count == 4);
}

static void testUpcoming(void) {
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1700000000];
    INAppointment *ongoing = [INAppointment new];
    ongoing.start = [now dateByAddingTimeInterval:-90];
    INAppointment *holiday = [INAppointment new];
    holiday.start = [now dateByAddingTimeInterval:90];
    holiday.allDay = YES;
    INAppointment *future = [INAppointment new];
    future.start = [now dateByAddingTimeInterval:300];
    INAppointment *outside = [INAppointment new];
    outside.start = [now dateByAddingTimeInterval:86400];
    NSArray *events = @[ongoing, holiday, future, outside];
    assert(nextTimedEvent(events, now) == future);
    assert(!nextTimedEvent(@[ongoing, holiday, outside], now));
    assert(!nextTimedEvent(@[], now));
    // No network or permission check. Even a populated agenda must not
    // supply a cue until the selected live calendar is authorized.
    rows = events;
    status = Snapshot;
    INUpcomingTime sample;
    INUpcoming(&sample);
    assert(sample.start == 0 && sample.seconds == 0);
    char buffer[8];
    assert(!INUpcomingTitle(future.start.timeIntervalSince1970, buffer, sizeof(buffer)));

    // Use an isolated account and simulated EventKit authorization. Truncation
    // must never split an emoji, and revocation must immediately hide the title.
    status = Ready;
    simulatedPermission = EKAuthorizationStatusFullAccess;
    [fixtureDefaults setObject:fixtureAddress forKey:addressKey];
    future.start = [NSDate dateWithTimeIntervalSinceNow:180];
    future.title = @"Meet🌿A";
    rows = @[future];
    INUpcoming(&sample);
    assert(sample.start == future.start.timeIntervalSince1970 && sample.seconds > 0 && sample.seconds <= 180);
    memset(buffer, 'X', sizeof(buffer));
    assert(INUpcomingTitle(sample.start, buffer, 7) == 4);
    assert(memcmp(buffer, "Meet", 4) == 0 && buffer[7] == 'X');
    assert(INUpcomingTitle(sample.start, buffer, 8) == 8);
    assert(memcmp(buffer, "Meet🌿", 8) == 0);
    assert(!INUpcomingTitle(sample.start + 1, buffer, 8));
    simulatedPermission = EKAuthorizationStatusDenied;
    assert(!INUpcomingTitle(sample.start, buffer, sizeof(buffer)));
    assert(!rows && INCalendarStatus() == Denied);
    INUpcoming(&sample);
    assert(sample.start == 0 && sample.seconds == 0);
    status = Unrequested;
}

static void testGoogleDay(void) {
    NSCalendar *local = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    NSDate *day = [local dateWithEra:1 year:2030 month:10 day:31 hour:0 minute:30 second:0 nanosecond:0];
    NSURL *url = googleDay(fixtureAddress, day);
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    assert([parts.scheme isEqual:@"https"] && [parts.host isEqual:@"calendar.google.com"]);
    assert([parts.path isEqual:@"/calendar/r/day/2030/10/31"] ||
           [parts.path isEqual:@"/calendar/u/0/r/day/2030/10/31"]);
    assert(!parts.user && !parts.password && !parts.fragment && !parts.port);
    assert(parts.queryItems.count == 1);
    assert([parts.queryItems.firstObject.name isEqual:@"authuser"]);
    assert([parts.queryItems.firstObject.value isEqual:fixtureAddress]);
}

static void testSnapshots(void) {
    NSDate *now = NSDate.date;
    double stamp = now.timeIntervalSince1970;
    NSDictionary *input = @{@"account": fixtureAddress, @"captured": @(stamp), @"events": @[
        @{@"title":@"Later", @"start":@(stamp+900), @"end":@(stamp+1200)},
        @{@"title":@"Earlier", @"start":@(stamp+60), @"end":@(stamp+180)},
        @{@"title":@"Past", @"start":@(stamp-120), @"end":@(stamp-60)}
    ]};
    NSData *data = [NSJSONSerialization dataWithJSONObject:input options:0 error:nil];
    loadSnapshot(data, @"other@example.com", now);
    assert(!snapshot);
    loadSnapshot(data, fixtureAddress, [now dateByAddingTimeInterval:86401]);
    assert(!snapshot);
    loadSnapshot(data, fixtureAddress, now);
    assert(snapshot.count == 2 && [snapshot[0].title isEqual:@"Earlier"]);
    discardSnapshot();
}

int main(void) {
    @autoreleasepool {
        NSString *domain = [@"Inlet.Tests." stringByAppendingString:NSUUID.UUID.UUIDString];
        fixtureDefaults = [[NSUserDefaults alloc] initWithSuiteName:domain];
        testLinking();
        testSnapshots();
        testAppointments();
        testGoogleDay();
        testUpcoming();
        [fixtureDefaults removePersistentDomainForName:domain];
        puts("PASS: account matching, calendar binding, event filtering, local dates and Google day links");
    }
}
