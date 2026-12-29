// Synthetic sessions, mock Core Audio devices and short-lived sleep processes
// only. No real players are opened, queried or controlled.
#import "../native/Media.m"
#import "../native/NowPlaying.m"
#include <assert.h>

#import <CoreAudio/CoreAudio.h>
#import <AudioToolbox/AudioHardwareService.h>

static Float32 fixtureLevel;
static UInt32 fixtureMute;
static BOOL hasMute, volumeReadOnly, muteReadOnly;
static int writes;
static AudioDeviceID route = 42;

static OSStatus fixtureRead(const AudioObjectPropertyAddress *key, void *out) {
    switch (key->mSelector) {
        case kAudioHardwarePropertyDefaultOutputDevice: *(AudioDeviceID *)out = route; return noErr;
        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume: *(Float32 *)out = fixtureLevel; return noErr;
        case kAudioDevicePropertyMute:
            if (!hasMute) return kAudioHardwareUnknownPropertyError;
            *(UInt32 *)out = fixtureMute;
            return noErr;
        default: return kAudioHardwareUnknownPropertyError;
    }
}
static BOOL fixtureWritable(const AudioObjectPropertyAddress *key) {
    return key->mSelector == kAudioDevicePropertyMute ? !muteReadOnly : !volumeReadOnly;
}
static OSStatus fixtureWrite(const AudioObjectPropertyAddress *key, const void *value) {
    assert(fixtureWritable(key));
    writes++;
    if (key->mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume) {
        fixtureLevel = *(const Float32 *)value;
    } else {
        assert(hasMute && key->mSelector == kAudioDevicePropertyMute);
        fixtureMute = *(const UInt32 *)value;
    }
    return noErr;
}

#define AudioObjectGetPropertyData(device, key, qsize, qualifier, size, out) fixtureRead(key, out)
#define AudioObjectSetPropertyData(device, key, qsize, qualifier, size, in) ((void)(size), fixtureWrite(key, in))
#define AudioObjectIsPropertySettable(device, key, out) (*(out) = fixtureWritable(key), noErr)
#define AudioObjectAddPropertyListenerBlock(device, key, queue, block) ((void)(block))
#define AudioObjectRemovePropertyListenerBlock(device, key, queue, block) ((void)(block))
#import "../native/Sensors.m"

static void testAudio(void) {
    fixtureLevel = 0.375f;
    INToggleMute();
    assert(fixtureLevel == 0 && INSensor(Mute) == 1);
    INToggleMute();
    assert(fixtureLevel == 0.375f && INSensor(Mute) == 0);
    INToggleMute();
    route++;
    INToggleMute();
    assert(fixtureLevel == 0); // Don't restore the previous device's level.
    INSetVolume(0.5);
    assert(fixtureLevel == 0.5f && INSensor(Mute) == 0);
    hasMute = YES;
    INToggleMute();
    assert(fixtureMute == 1 && fixtureLevel == 0.5f);
    INSetVolume(0.5);
    assert(fixtureMute == 0);
    int before = writes;
    INSetVolume(0.5);
    INSetVolume(NAN);
    volumeReadOnly = muteReadOnly = YES;
    INSetVolume(0.75);
    INToggleMute();
    assert(INSensor(Volume) < 0 && writes == before);

    volumeReadOnly = NO;
    INToggleMute();
    assert(fixtureLevel == 0 && fixtureMute == 0 && INSensor(Mute) == 1);
    INToggleMute();
    assert(fixtureLevel == 0.5f && INSensor(Mute) == 0);
    fixtureMute = 1;
    INSetVolume(0.25);
    INToggleMute();
    assert(fixtureLevel == 0.25f && fixtureMute == 1 && INSensor(Mute) == 1);
    volumeReadOnly = YES;
    muteReadOnly = NO;
    INSetVolume(0.75);
    INToggleMute();
    assert(INSensor(Volume) < 0 && fixtureLevel == 0.25f && fixtureMute == 0);
}

// A URL-only stand-in for the selected application and workspace lookup.
@interface PlayerFixture : NSObject
@property(copy) NSURL *bundleURL;
@end
@implementation PlayerFixture
- (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)identifier {
    assert([identifier isEqual:music]);
    return [NSURL fileURLWithPath:@"/fixture/Music.app"];
}
@end

static void testPlayerURL(void) {
    PlayerFixture *app = [PlayerFixture new];
    id workspace = [PlayerFixture new];
    INTrack *active = [INTrack new];
    active.source = spotify;
    app.bundleURL = [NSURL fileURLWithPath:@"/fixture/Spotify.app"];
    assert([playerURL(nil, (id)app, workspace) isEqual:app.bundleURL]);
    assert([playerURL(active, (id)app, workspace) isEqual:app.bundleURL]);
    assert([playerURL(nil, nil, workspace).lastPathComponent isEqual:@"Music.app"]);
    assert(!playerURL(active, nil, workspace));
    app.bundleURL = nil;
    assert(!playerURL(nil, (id)app, workspace));
}

static void testBrowser(void) {
    NSMutableDictionary *sample = [@{
        @"bundleIdentifier": @"org.mozilla.firefox",
        @"title": @"Demo 🎵", @"artist": @"Sample artist", @"playing": @YES,
        @"durationMicros": @240000000, @"timestampEpochMicros": @120000000,
        @"elapsedTimeMicros": @6000000, @"playbackRate": @1.5
    } mutableCopy];
    double started = now();
    systemTrack = decodeSession(sample, 130, started, nil);
    assert(systemTrack.system && systemTrack.playing);
    assert(systemTrack.position == 21 && systemTrack.duration == 240);
    current = [INTrack new];
    current.source = music;
    current.title = @"Paused Music window";
    assert(selected() == systemTrack);
    assert([INMediaText(0) isEqual:@"Demo 🎵"]);
    assert([INMediaText(1) isEqual:@"Sample artist"]);
    assert(INMediaValue(0) == 1 && INMediaValue(2) == 240);
    systemTrack.timestamp -= 2;
    assert(INMediaValue(1) >= 24);
    sample[@"playing"] = @NO;
    systemTrack = decodeSession(sample, 130, started - 120, nil);
    assert(INMediaValue(1) == 6 && INMediaValue(0) == 0);
    current.playing = YES;
    current.timestamp = systemTrack.timestamp - 1;
    assert(selected() == systemTrack);
    current.timestamp = systemTrack.timestamp + 1;
    assert(selected() == current);
    sample[@"playing"] = @YES;
    sample[@"parentApplicationBundleIdentifier"] = @"com.apple.Safari";
    systemTrack = decodeSession(sample, 500, started, nil);
    assert([systemTrack.source isEqual:@"com.apple.Safari"]);
    assert(INMediaValue(1) == 240);
    assert(!decodeSession(@{}, 0, 0, nil));
    sample[@"title"] = NSNull.null;
    assert(!decodeSession(sample, 0, 0, nil));
    systemTrack = nil;
    assert(selected() == current);
    current = nil;
    assert(INMediaValue(3) == 0);
}

static void testCovers(void) {
    NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:512
        pixelsHigh:256 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSData *png = [pixels representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSDictionary *song = @{@"bundleIdentifier": @"example.mock", @"title": @"Demo",
                           @"artworkData": [png base64EncodedStringWithOptions:0]};
    NSCache *covers = [NSCache new];
    INTrack *first = decodeSession(song, 0, 0, covers);
    INTrack *second = decodeSession(song, 0, 0, covers);
    assert(first.art.size.width == 256 && first.art.size.height == 128);
    assert(first.art == second.art);
    current = first;
    systemTrack = second;
    second.art = nil;
    assert(INMediaCover() == first.art);
    second.title = @"Other";
    assert(!INMediaCover());
    current = systemTrack = nil;
}

static NSTask *sleeper(void) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/bin/sleep"];
    task.arguments = @[@"3"];
    assert([task launchAndReturnError:nil]);
    return task;
}

static void testQueuedTransportStop(void) {
    // No adapter is bundled with the test binary. Hold the same launch lock
    // as INTransport so teardown wins while one operation runs and one waits.
    assert(!adapter(@[]));
    NSTask *feed = stream = sleeper();
    NSOperationQueue *queue = commands = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    NSOperation *first;
    @synchronized (queue) {
        INTransport(2, 0);
        first = queue.operations.firstObject;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
        while (!first.executing && deadline.timeIntervalSinceNow > 0) [NSThread sleepForTimeInterval:0.001];
        assert(first.executing);
        INTransport(3, 0);
        NSArray<NSOperation *> *both = queue.operations;
        assert(both.count == 2);
        INUnsubscribe();
        assert(queue.suspended && both[0].cancelled && both[1].cancelled);
    }
    [first waitUntilFinished];
    queue.suspended = NO;
    [queue waitUntilAllOperationsAreFinished];
    [feed waitUntilExit];
    assert(!stream && !commands && !command && feed.terminationReason == NSTaskTerminationReasonUncaughtSignal);
}

static void testStop(BOOL useSignal) {
    // Never start a real subscription. Substitute harmless local children.
    assert(NSApp == nil);
    mediaQueue = dispatch_queue_create("test.mock", DISPATCH_QUEUE_SERIAL);
    observeTermination();
    NSTask *feed = stream = sleeper();
    NSTask *control = command = sleeper();
    commands = [NSOperationQueue new];
    NSUInteger initialUpdates = updatesReceived;
    if (useSignal) {
        assert(terminationSource);
        assert(kill(getpid(), SIGTERM) == 0);
    } else {
        handleSession(@{}, lifecycle, nil); // This delayed frame must not be published.
        [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationWillTerminateNotification object:nil];
    }
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:1.5];
    do {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    } while (end.timeIntervalSinceNow > 0 && (feed.running || control.running));
    assert(!feed.running && !control.running && !stream && !command && !commands);
    assert(feed.terminationReason == NSTaskTerminationReasonUncaughtSignal);
    assert(control.terminationReason == NSTaskTerminationReasonUncaughtSignal);
    assert(!terminationSource && !terminationObserver && !mediaQueue);
    assert(updatesReceived == initialUpdates);
    INMediaStop(); // Safe on the final host cleanup path as well.
}

static void testStreaming(void) {
    NSPipe *pipe = NSPipe.pipe;
    dispatch_semaphore_t signal = dispatch_semaphore_create(0);
    dispatch_group_t reader = dispatch_group_create();
    __block NSInteger messages = 0;
    dispatch_group_async(reader, dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        readFeed(pipe.fileHandleForReading, ^(NSDictionary *d) {
            if (messages == 0) assert([d[@"title"] isEqual:@"Echo"]);
            else assert(!d.count);
            messages++;
            dispatch_semaphore_signal(signal);
        });
    });
    NSFileHandle *writer = pipe.fileHandleForWriting;
    NSString *part = @"invalid\n{\"type\":\"data\",\"diff\":false,\"payload\":{\"title\":\"Ec";
    [writer writeData:[part dataUsingEncoding:NSUTF8StringEncoding]];
    [writer writeData:[@"ho\"}}\n" dataUsingEncoding:NSUTF8StringEncoding]];
    // This must arrive before EOF even though the producer is still running.
    assert(!dispatch_semaphore_wait(signal, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 2)));
    [writer writeData:[@"{\"type\":\"data\",\"diff\":true,\"payload\":{}}\n{\"type\":\"data\",\"diff\":false,\"payload\":{}}\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [writer closeFile];
    assert(!dispatch_group_wait(reader, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 2)));
    assert(messages == 2);
}

int main(void) {
    @autoreleasepool {
        testAudio();
        testPlayerURL();
        testBrowser();
        testCovers();
        testStop(NO);
        testStop(YES);
        testQueuedTransportStop();
        testStreaming();
        assert([operation(1,0) isEqual:(@[@"send",@"5"])]);
        assert([operation(2,0) isEqual:(@[@"send",@"2"])]);
        assert([operation(3,0) isEqual:(@[@"send",@"4"])]);
        assert([operation(4,3.25) isEqual:(@[@"seek",@"3250000"])]);
        assert(!operation(4,NAN) && !operation(4,-1) && !operation(5,0));
        puts("PASS: media, artwork cache, stream parsing, mouse volume, mute, AppKit and SIGTERM cleanup");
    }
    return 0;
}
