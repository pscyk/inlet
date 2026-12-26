// No app launches or media commands. Exercise the actual stream parser,
// control mapping and session selection with synthetic local data.
#import "../native/Media.m"
#import "../native/NowPlaying.m"
#include <assert.h>

static void testBrowser(void) {
    NSMutableDictionary *sample = [@{
        @"bundleIdentifier": @"org.mozilla.firefox",
        @"title": @"Demo 🎵", @"artist": @"Sample artist", @"playing": @YES,
        @"durationMicros": @240000000, @"timestampEpochMicros": @120000000,
        @"elapsedTimeMicros": @6000000, @"playbackRate": @1.5
    } mutableCopy];
    double started = now();
    systemTrack = decodeSession(sample, 130, started);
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
    systemTrack = decodeSession(sample, 130, started - 120);
    assert(INMediaValue(1) == 6 && INMediaValue(0) == 0);
    sample[@"playing"] = @YES;
    sample[@"parentApplicationBundleIdentifier"] = @"com.apple.Safari";
    systemTrack = decodeSession(sample, 500, started);
    assert([systemTrack.source isEqual:@"com.apple.Safari"]);
    assert(INMediaValue(1) == 240);
    assert(!decodeSession(@{}, 0, 0));
    sample[@"title"] = NSNull.null;
    assert(!decodeSession(sample, 0, 0));
    systemTrack = nil;
    assert(selected() == current);
    current = nil;
    assert(INMediaValue(3) == 0);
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
        testBrowser();
        testStreaming();
        assert([operation(1,0) isEqual:(@[@"send",@"5"])]);
        assert([operation(2,0) isEqual:(@[@"send",@"2"])]);
        assert([operation(3,0) isEqual:(@[@"send",@"4"])]);
        assert([operation(4,3.25) isEqual:(@[@"seek",@"3250000"])]);
        assert(!operation(4,NAN) && !operation(4,-1) && !operation(5,0));
        puts("PASS: browser sessions, live pipe updates, playback position and command arguments");
    }
    return 0;
}
