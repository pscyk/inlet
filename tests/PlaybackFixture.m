// Drive Inlet's real Blood loop and offscreen painter with simulated media.
// No window, user defaults, sensor sampling, player process or EventKit.
#import "Bridge.h"
#import "Media.h"
#import "Access.h"
#import <QuartzCore/QuartzCore.h>

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
static NSView *view;
static CALayer *root;
static void *pool;
static long long micros;
static BOOL pinned, opened, updates;
static int iterations, polls, draws;
static double height;

static void require(BOOL ok, const char *reason) {
    if (!ok) { fprintf(stderr, "Playback fixture failed: %s\n", reason); exit(1); }
}

double INStart(int mode) {
    pool = objc_autoreleasePoolPush();
    require(mode == 0 && getenv("PINNED") && getenv("UPDATES"), "use benchmark-playback.sh");
    pinned = atoi(getenv("PINNED")) != 0;
    updates = atoi(getenv("UPDATES")) != 0;
    view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 472, 229)];
    root = CALayer.layer;
    root.bounds = view.bounds;
    return 100;
}

static void finishRun(void) {
    NSArray<CALayer *> *bars = root.sublayers.firstObject.sublayers;
    printf("%-7s  %d updates/s  %3d draws  %3d polls  %lu bars\n",
        pinned ? "pinned" : "compact", updates, draws, polls, (unsigned long)bars.count);
    require(height == (pinned ? 229 : 38), "unexpected playback surface");
    require(bars.count == 5, "expected five playback bars");
    for (CALayer *bar in bars) require([bar animationForKey:@"playback"] != nil, "missing animation");
    // A compact, unchanged track needs at most one periodic refresh plus boundary slack.
    // Visible progress and new metadata should update roughly once a second.
    if (pinned || updates) require(draws >= 24 && draws <= 34, "expected about one redraw per second");
    else require(draws <= 2, "excessive compact redraws");
    exit(0);
}

double INNow(void) { return 100 + micros / 1e6; }
void INNext(double wait, INEvent *event) {
    objc_autoreleasePoolPop(pool);
    pool = objc_autoreleasePoolPush();
    require(++iterations < 10000 && wait >= 0 && wait < 5, "invalid scheduler wait");
    micros += llround(wait * 1e6);
    if (micros >= 35000000) finishRun();
    if (micros >= 5000000) ++polls;
    int kind = 0;
    if (pinned && !opened && micros >= 1000000) {
        kind = 10; // Option-click during warmup, then keep the pointer outside.
        opened = YES;
    }
    *event = (INEvent){INNow(), -900, -900, 0, 209, 38, kind, 0};
}

BOOL INPanelLive(void) { return YES; }
void INPresent(CGImageRef image, double w, double h, __unused NSString *tip) {
    require(image && CGImageGetWidth(image) == w * 2 && CGImageGetHeight(image) == h * 2, "invalid frame");
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    root.contents = (__bridge id)image;
    INUpdateWave(root, h);
    [CATransaction commit];
    INAccessEnd(view);
    height = h;
    if (micros >= 5000000) ++draws;
}

uint64_t INMediaUpdates(void) { return 1 + (updates ? micros / 1000000 : 0); }
double INMediaValue(int field) { return field == 1 ? 74 + micros / 1e6 : field == 2 ? 238 : 1; }
void INMediaRefresh(void) {}
NSImage *INMediaArt(void) { return nil; }
NSImage *INMediaCover(void) { return nil; }
uint64_t INRead(int key, __unused int index, void *out, size_t capacity) {
    const char *value = key == 6 ? "Sunrise over the inlet" : key == 7 ? "Inlet demo" : key == 8 ? "Firefox" : "";
    size_t n = MIN(capacity, strlen(value));
    memcpy(out, value, n);
    return n;
}
void INSensorsRefresh(void) {}
double INSensor(int key) {
    static const double values[] = {0.42, 0, 0.66, 0.8, 1, 0, 0, 0, 0};
    return key >= 0 && key < 9 ? values[key] : -1;
}

int INSetting(const void *key, size_t len, int fallback) {
    return len == 12 && !memcmp(key, "tipDismissed", 12) ? 1 : fallback;
}
void INSetScreen(__unused int mode) {}
void INKeyboard(__unused int active) {}
void INLocalTime(void) {}
int INDatePart(__unused int key) { return 1; }
double INWallTime(void) { return 1700000000 + INNow(); }
typedef struct { double base, length, left, end; } TimerRecord;
void INTimerLoad(TimerRecord *out) { *out = (TimerRecord){0}; }
int INCalendarStatus(void) { return 5; }
int INCalendarCount(void) { return 0; }
int INLoginStatus(void) { return 5; }

// Fail closed if a future version touches any live integration in this scenario.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-parameter"
#define FORBID(signature) signature { fprintf(stderr, "Unexpected %s\n", __func__); exit(1); }
FORBID(void INStop(void))
FORBID(void INAccessClick(double x, double y))
FORBID(void INSetSetting(const void *key, size_t len, int value))
FORBID(int INExportSettings(void))
FORBID(int INImportSettings(void))
FORBID(void INLoginToggle(void))
FORBID(int INSetShortcut(int choice))
FORBID(void INHaptic(void))
FORBID(void INChime(void))
FORBID(void INTimerSave(const TimerRecord *record))
FORBID(uint64_t INTimerEnd(double seconds, void *data, size_t capacity))
FORBID(void INSetVolume(double value))
FORBID(void INToggleMute(void))
FORBID(void INMediaAction(int action, double value))
FORBID(void INCalendarRefresh(void))
FORBID(void INUpcoming(void *record))
FORBID(uint64_t INUpcomingTitle(double start, void *out, size_t capacity))
FORBID(void INCalendarImport(void))
FORBID(void INCalendarChoose(void))
FORBID(void INCalendarConnect(void))
FORBID(void INCalendarOpen(int index))
#pragma clang diagnostic pop
