#import "NowPlaying.h"
#include <unistd.h>
#include <errno.h>

// The BSD-licensed adapter is built and signed inside the app bundle.
// Paths and operations are fixed. Metadata is never passed into a command.
static NSTask *stream, *command;
static INNowPlayingHandler handler;
static dispatch_queue_t updates;
static NSOperationQueue *commands;
static NSTimeInterval retryAt;
static BOOL available;
static const NSUInteger maxFrame = 24 * 1024 * 1024;

static NSTask *adapter(NSArray<NSString *> *args) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSURL *script = [bundle URLForResource:@"mediaremote-adapter" withExtension:@"pl"];
    NSURL *framework = [bundle.privateFrameworksURL URLByAppendingPathComponent:@"MediaRemoteAdapter.framework"];
    if (!script || ![framework checkResourceIsReachableAndReturnError:nil]) return nil;
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/perl"];
    task.arguments = [@[script.path, framework.path] arrayByAddingObjectsFromArray:args];
    task.environment = @{@"PATH":@"/usr/bin:/bin", @"LANG":@"en_US.UTF-8"};
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    return task;
}

static void emitFrame(NSData *data, INNowPlayingHandler consume) {
    NSDictionary *message = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![message isKindOfClass:NSDictionary.class] || ![message[@"type"] isEqual:@"data"] ||
        ![message[@"payload"] isKindOfClass:NSDictionary.class] ||
        ![message[@"diff"] isEqual:@NO]) return;
    consume(message[@"payload"]);
}

static void readFeed(NSFileHandle *pipe, INNowPlayingHandler consume) {
    NSMutableData *frame = [NSMutableData data];
    BOOL oversize = NO;
    for (;;) {
        @autoreleasepool {
            // read(2) returns on the first available bytes. Asking NSFileHandle
            // for a fixed length can block until enough updates fill the pipe.
            uint8_t chunk[8192];
            ssize_t count = read(pipe.fileDescriptor, chunk, sizeof(chunk));
            if (count < 0 && errno == EINTR) continue;
            if (count <= 0) break;
            const uint8_t *start = chunk, *end = start + count;
            while (start < end) {
                const uint8_t *newline = memchr(start, '\n', end - start);
                NSUInteger n = (newline ?: end) - start;
                if (frame.length + n > maxFrame) oversize = YES;
                if (!oversize) [frame appendBytes:start length:n];
                if (!newline) break;
                if (frame.length && !oversize) emitFrame(frame, consume);
                [frame setLength:0];
                oversize = NO;
                start = newline + 1;
            }
        }
    }
    [pipe closeAndReturnError:nil];
}

void INCheckSubscription(void) {
    if (!available || !handler || stream || NSProcessInfo.processInfo.systemUptime < retryAt) return;
    retryAt = NSProcessInfo.processInfo.systemUptime + 30;
    // A change to an untitled session must clear the previous controls too.
    NSTask *task = adapter(@[@"stream", @"--no-diff", @"--allow-missing-title", @"--micros", @"--debounce=80"]);
    if (!task) { available = NO; return; }
    NSPipe *pipe = NSPipe.pipe;
    task.standardOutput = pipe;
    if (![task launchAndReturnError:nil]) return;
    stream = task;
    INNowPlayingHandler consume = handler;
    dispatch_async(updates, ^{
        readFeed(pipe.fileHandleForReading, consume);
        consume(@{});
        dispatch_async(dispatch_get_main_queue(), ^{
            if (stream == task) {
                if (task.running) [task terminate];
                stream = nil;
            }
        });
    });
}

void INSubscribe(INNowPlayingHandler consume) {
    updates = dispatch_queue_create("inlet.now-playing", DISPATCH_QUEUE_SERIAL);
    commands = [NSOperationQueue new];
    commands.name = @"inlet.transport";
    commands.maxConcurrentOperationCount = 1;
    retryAt = 0;
    handler = [consume copy];
    available = [NSFileManager.defaultManager isExecutableFileAtPath:@"/usr/bin/perl"];
    INCheckSubscription();
}

void INUnsubscribe(void) {
    handler = nil;
    @synchronized (commands) {
        commands.suspended = YES;
        [commands cancelAllOperations];
        if (command.running) [command terminate];
        command = nil;
    }
    commands = nil;
    if (stream.running) [stream terminate];
    stream = nil;
    updates = nil;
}

static NSArray *operation(int action, double seconds) {
    switch (action) {
        case 1: return @[@"send", @"5"];
        case 2: return @[@"send", @"2"];
        case 3: return @[@"send", @"4"];
        case 4:
            if (!isfinite(seconds) || seconds < 0 || seconds > 1e9) return nil;
            return @[@"seek", [NSString stringWithFormat:@"%lld", llround(seconds * 1000000)]];
        default: return nil;
    }
}

void INTransport(int action, double seconds) {
    NSArray *args = operation(action, seconds);
    if (!args || !stream.running) return;
    NSTask *owner = stream;
    __weak NSOperationQueue *pending = commands;
    [commands addOperationWithBlock:^{
        @autoreleasepool {
            NSOperationQueue *queue = pending;
            if (!queue) return;
            NSTask *task = adapter(args);
            @synchronized (queue) {
                // A request queued just before Quit must never launch after teardown.
                if (queue.suspended || !owner.running || ![task launchAndReturnError:nil]) return;
                command = task;
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC),
                dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    if (task.running) [task terminate];
                });
            [task waitUntilExit];
        }
    }];
}
