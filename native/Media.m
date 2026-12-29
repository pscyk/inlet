#import "Media.h"
#import "NowPlaying.h"
#import <CoreServices/CoreServices.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <ImageIO/ImageIO.h>
#include <stdatomic.h>

static NSString *const music = @"com.apple.Music";
static NSString *const spotify = @"com.spotify.client";
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

// Snapshots are immutable once handed to the main thread. Interpolate the
// playhead between samples, so animating the island never talks to a player.
@interface INTrack : NSObject
@property(copy) NSString *source, *title, *artist, *application;
@property BOOL playing, checkedArt;
@property double position, duration, timestamp, rate;
@property BOOL system;
@property(strong) NSImage *art, *icon;
@end
@implementation INTrack
@end

static INTrack *current, *systemTrack;
static NSUInteger updatesReceived;
static dispatch_queue_t mediaQueue;
static BOOL sampling;
static double nextSample;
static NSUInteger revision;
// Worker queues and consent prompts can outlive the subscription that started them.
static atomic_uint lifecycle;
static NSArray *playerObservers;
static id terminationObserver;
static dispatch_source_t terminationSource;
static sig_t previousTerm;

static double elapsed(INTrack *track) {
    double t = track.position + (track.playing ? (now() - track.timestamp) * (track.system ? track.rate : 1.0) : 0);
    return track.duration > 0 ? MIN(t, track.duration) : t;
}

static BOOL sameSong(INTrack *a, INTrack *b) {
    return [a.source isEqual:b.source] && [a.title isEqual:b.title] && [a.artist isEqual:b.artist];
}

static NSString *text(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static double seconds(id value) {
    double n = [value isKindOfClass:NSNumber.class] ? [value doubleValue] : 0;
    return isfinite(n) && n > 0 ? n : 0;
}

// Music and Spotify announce track changes even without Automation access.
static void receive(NSString *source, NSDictionary *info) {
    NSString *state = text(info[@"Player State"]);
    BOOL playing = [state isEqual:@"Playing"];
    BOOL selected = [source isEqual:current.source];
    if ([state isEqual:@"Stopped"]) {
        if (selected) { current = nil; revision++; updatesReceived++; nextSample = 0; }
        return;
    }
    if (!playing && (![state isEqual:@"Paused"] || (!selected && current.playing))) return;
    INTrack *track = [INTrack new];
    track.source = source;
    track.playing = playing;
    track.title = text(info[@"Name"]);
    track.artist = text(info[@"Artist"]);
    track.duration = seconds(info[@"Total Time"] ?: info[@"Duration"]) / 1000;
    track.timestamp = now();
    if (!track.title.length) {
        if (!selected) return;
        track.title = current.title;
        track.artist = current.artist;
    }
    if (sameSong(current, track)) {
        track.art = current.art;
        track.checkedArt = current.checkedArt;
        track.position = elapsed(current);
        if (!track.duration) track.duration = current.duration;
        if (playing && track.duration && track.position >= track.duration) track.position = 0;
    }
    if (info[@"Playback Position"]) track.position = seconds(info[@"Playback Position"]);
    current = track;
    revision++;
    updatesReceived++;
    nextSample = 0;
}

// Apple event codes come from the players' scripting dictionaries. Target a
// running PID only, so a race with Quit cannot relaunch the application.
typedef NSAppleEventDescriptor AE;
static AE *object(OSType kind, OSType form, AE *key, AE *parent) {
    AE *record = [AE recordDescriptor];
    [record setDescriptor:[AE descriptorWithTypeCode:kind] forKeyword:keyAEDesiredClass];
    [record setDescriptor:[AE descriptorWithEnumCode:form] forKeyword:keyAEKeyForm];
    [record setDescriptor:key forKeyword:keyAEKeyData];
    [record setDescriptor:parent ?: [AE nullDescriptor] forKeyword:keyAEContainer];
    return [record coerceToDescriptorType:typeObjectSpecifier];
}

static AE *property(OSType code, AE *parent) {
    return object(cProperty, formPropertyID, [AE descriptorWithTypeCode:code], parent);
}

static AE *sendEvent(AE *target, OSType suite, OSType command, AE *direct, AE *value) {
    AE *event = [AE appleEventWithEventClass:suite eventID:command targetDescriptor:target
                                   returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    if (direct) [event setParamDescriptor:direct forKeyword:keyDirectObject];
    if (value) [event setParamDescriptor:value forKeyword:keyAEData];
    NSAppleEventSendOptions flags = NSAppleEventSendWaitForReply | NSAppleEventSendNeverInteract
                                    | kAEDoNotPromptForUserConsent;
    AE *reply = [event sendEventWithOptions:flags timeout:0.6 error:nil];
    return [reply paramDescriptorForKeyword:keyErrorNumber].int32Value ? nil : reply;
}

static AE *readValue(AE *target, OSType code, AE *parent) {
    AE *reply = sendEvent(target, kAECoreSuite, kAEGetData, property(code, parent), nil);
    return [reply paramDescriptorForKeyword:keyDirectObject];
}

static AE *permitted(NSRunningApplication *app, BOOL ask) {
    if (!app || app.terminated) return nil;
    AE *target = [AE descriptorWithProcessIdentifier:app.processIdentifier];
    return target && AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) == noErr
        ? target : nil;
}

// Decode once off the main thread. Avoid retaining and resampling the full
// album cover whenever the island animates.
static NSImage *thumbnail(NSData *bytes) {
    if (!bytes.length || bytes.length > 16000000) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes, NULL);
    if (!source) return nil;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                              (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                              (id)kCGImageSourceThumbnailMaxPixelSize: @256,
                              (id)kCGImageSourceShouldCacheImmediately: @YES};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    NSImage *result = [[NSImage alloc] initWithCGImage:image size:NSZeroSize];
    CGImageRelease(image);
    return result;
}

static INTrack *sample(NSRunningApplication *app, INTrack *last) {
    AE *target = permitted(app, NO);
    if (!target) return nil;
    OSType state = readValue(target, 'pPlS', nil).enumCodeValue;
    if (state == 'kPSS') return [INTrack new]; // Explicit stop, distinct from a read failure.
    if (state != 'kPSP' && state != 'kPSp') return nil;
    AE *song = property('pTrk', nil);
    INTrack *track = [INTrack new];
    track.source = app.bundleIdentifier;
    track.playing = state == 'kPSP';
    track.title = readValue(target, 'pnam', song).stringValue;
    if (!track.title.length) return nil;
    track.artist = readValue(target, 'pArt', song).stringValue ?: @"";
    track.duration = seconds(@(readValue(target, 'pDur', song).doubleValue));
    if ([track.source isEqual:spotify]) track.duration /= 1000;
    track.position = seconds(@(readValue(target, 'pPos', nil).doubleValue));
    track.timestamp = now();
    if (sameSong(last, track) && last.checkedArt) {
        track.art = last.art;
    } else if ([track.source isEqual:music]) {
        AE *art = object('cArt', formAbsolutePosition, [AE descriptorWithInt32:1], song);
        track.art = thumbnail(readValue(target, 'pRaw', art).data);
    }
    track.checkedArt = YES;
    return track;
}

static NSRunningApplication *running(NSString *bundle) {
    return [NSRunningApplication runningApplicationsWithBundleIdentifier:bundle].firstObject;
}

// MediaRemote publishes epoch timestamps in microseconds. Convert once to
// system uptime and interpolate locally, including non-1x browser playback.
static INTrack *decodeSession(NSDictionary *d, double epoch, double uptime, NSCache *covers) {
    NSString *title = text(d[@"title"]);
    NSString *bundle = text(d[@"parentApplicationBundleIdentifier"]);
    if (!bundle.length) bundle = text(d[@"bundleIdentifier"]);
    if (!title.length || !bundle.length) return nil;
    INTrack *t = [INTrack new];
    t.system = YES;
    t.source = bundle;
    t.title = title;
    t.artist = text(d[@"artist"]);
    t.playing = [d[@"playing"] isEqual:@YES];
    t.duration = seconds(d[@"durationMicros"]) / 1e6;
    t.position = seconds(d[@"elapsedTimeMicros"]) / 1e6;
    t.rate = seconds(d[@"playbackRate"]) ?: 1.0;
    double when = seconds(d[@"timestampEpochMicros"]) / 1e6;
    if (when && t.playing && [d[@"elapsedTimeMicros"] isKindOfClass:NSNumber.class])
        t.position += fmax(0,epoch-when) * t.rate;
    if (t.duration > 0) t.position = fmin(t.position, t.duration);
    t.timestamp = uptime;
    NSString *base64 = text(d[@"artworkData"]);
    if (base64.length && base64.length < 22000000) {
        // Full stream updates frequently resend identical artwork on pauses,
        // seeks and rate changes. Keep just one decoded thumbnail per feed.
        t.art = [covers objectForKey:base64];
        if (!t.art) {
            t.art = thumbnail([[NSData alloc] initWithBase64EncodedString:base64 options:0]);
            if (t.art && base64.length <= 4000000) [covers setObject:t.art forKey:base64];
        }
    }
    return t;
}

static void handleSession(NSDictionary *payload, unsigned session, NSCache *covers) {
    if (session != lifecycle) return;
    INTrack *track = decodeSession(payload, NSDate.date.timeIntervalSince1970, now(), covers);
    if (!track) [covers removeAllObjects];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (session != lifecycle) return;
        if (track) {
            NSRunningApplication *app = running(track.source);
            track.application = app.localizedName ?: track.source;
            if (!track.art && sameSong(track, systemTrack)) track.art = systemTrack.art;
            if (!track.art) track.icon = app.icon;
        }
        systemTrack = track;
        updatesReceived++;
    });
}

static INTrack *selected(void) {
    // A stale Music notification must not take over when a browser pauses.
    // A different player can take over if it started after the system update.
    if (systemTrack && (systemTrack.playing || !current.playing || current.timestamp <= systemTrack.timestamp ||
                        [systemTrack.source isEqual:current.source])) return systemTrack;
    return current;
}

void INMediaStop(void) {
    lifecycle++;
    if (terminationSource) {
        dispatch_source_cancel(terminationSource);
        signal(SIGTERM, previousTerm);
        terminationSource = nil;
    }
    if (terminationObserver) [NSNotificationCenter.defaultCenter removeObserver:terminationObserver];
    terminationObserver = nil;
    for (id observer in playerObservers) [NSDistributedNotificationCenter.defaultCenter removeObserver:observer];
    playerObservers = nil;
    INUnsubscribe();
    mediaQueue = nil;
    current = systemTrack = nil;
    sampling = NO;
    nextSample = 0;
    revision++;
}
uint64_t INMediaUpdates(void) { return updatesReceived; }

static void observeTermination(void) {
    terminationObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillTerminateNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n) { INMediaStop(); }];
    // Command-line termination does not post the AppKit notification. Run all
    // Objective-C cleanup on the main queue, never in a POSIX signal handler.
    previousTerm = signal(SIGTERM, SIG_IGN);
    if (previousTerm == SIG_ERR) return;
    terminationSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(terminationSource, ^{
        INMediaStop();
        [NSApp terminate:nil];
    });
    dispatch_activate(terminationSource);
}

void INMediaStart(void) {
    if (mediaQueue) return;
    mediaQueue = dispatch_queue_create("inlet.players", DISPATCH_QUEUE_SERIAL);
    unsigned session = lifecycle;
    NSCache *covers = [NSCache new];
    covers.countLimit = 1;
    observeTermination();
    INSubscribe(^(NSDictionary *d) { handleSession(d, session, covers); });
    NSDictionary *sources = @{@"com.apple.Music.playerInfo": music,
                              @"com.spotify.client.PlaybackStateChanged": spotify};
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *name in sources) {
        id token = [NSDistributedNotificationCenter.defaultCenter addObserverForName:name object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (session == lifecycle) receive(sources[name], note.userInfo);
            }];
        [tokens addObject:token];
    }
    playerObservers = tokens.copy;
    INMediaRefresh();
}

void INMediaRefresh(void) {
    if (!mediaQueue) return;
    INCheckSubscription();
    if (systemTrack && !running(systemTrack.source)) {
        systemTrack = nil;
        updatesReceived++;
    }
    if (current && !running(current.source)) { current = nil; revision++; updatesReceived++; nextSample = 0; }
    if (systemTrack.playing || sampling || now() < nextSample) return;
    NSRunningApplication *first = running(current.source ?: music);
    NSRunningApplication *second = running([current.source isEqual:spotify] ? music : spotify);
    if (!first && !second) { nextSample = now() + 5; return; }
    sampling = YES;
    NSUInteger token = revision;
    INTrack *last = current;
    unsigned session = lifecycle;
    dispatch_async(mediaQueue, ^{
        if (session != lifecycle) return;
        INTrack *result = sample(first, last) ?: last;
        if (!result.playing && second && session == lifecycle) {
            INTrack *other = sample(second, nil);
            if (other.playing || (!result.source && other.source)) result = other;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (session != lifecycle) return;
            sampling = NO;
            if (revision != token) return; // A notification or click won the race.
            current = result.source ? result : nil;
            if (current || last) updatesReceived++;
            nextSample = now() + (current.playing ? 5 : 12);
        });
    });
}

NSString *INMediaText(int field) {
    INTrack *active = selected();
    if (field == 0) return active.title ?: @"";
    if (field == 1) return active.artist ?: @"";
    if (field == 2 && active) return active.application ?: ([active.source isEqual:music] ? @"Music" : @"Spotify");
    return @"";
}

NSImage *INMediaArt(void) {
    return INMediaCover() ?: selected().icon;
}
NSImage *INMediaCover(void) {
    INTrack *active = selected();
    if (!active.art && active.system && sameSong(active, current)) return current.art;
    return active.art;
}

double INMediaValue(int field) {
    INTrack *active = selected();
    switch (field) {
        case 0: return active.playing;
        case 1: return elapsed(active);
        case 2: return active.duration;
        case 3: return active != nil;
        default: return 0;
    }
}

// Best effort for other players. macOS may require Accessibility permission.
static void mediaKey(int action) {
    int key = action == 1 ? NX_KEYTYPE_PREVIOUS : action == 2 ? NX_KEYTYPE_PLAY : NX_KEYTYPE_NEXT;
    for (int phase = 0xA; phase <= 0xB; phase++) {
        NSEvent *event = [NSEvent otherEventWithType:NSEventTypeSystemDefined location:NSZeroPoint
            modifierFlags:phase << 8 timestamp:now() windowNumber:0 context:nil subtype:8
            data1:(key << 16) | (phase << 8) data2:-1];
        if (event.CGEvent) CGEventPost(kCGHIDEventTap, event.CGEvent);
    }
}

static NSURL *playerURL(INTrack *active, NSRunningApplication *app, NSWorkspace *workspace) {
    // Prefer the running player even while idle. If the selected player quit,
    // don't redirect its button to a different application.
    if (app || active) return app.bundleURL;
    return [workspace URLForApplicationWithBundleIdentifier:music];
}

void INMediaAction(int action, double value) {
    if (!mediaQueue || action < 1 || action > 5) return;
    INTrack *active = selected();
    NSRunningApplication *app = active ? running(active.source) : running(spotify) ?: running(music);
    if (active.system) {
        if (!app) return;
        if (action == 5) { [app activateWithOptions:0]; return; }
        if (action == 4 && (!isfinite(value) || active.duration <= 0)) return;
        INTransport(action, fmax(0, fmin(value, active.duration)));
        return;
    }
    if (action == 5) {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        NSURL *url = playerURL(active, app, workspace);
        if (url) [workspace openApplicationAtURL:url configuration:NSWorkspaceOpenConfiguration.configuration
                               completionHandler:nil];
        return;
    }
    if (action == 4 && (!current || current.duration <= 0 || !isfinite(value))) return;
    // A global media key can control an unrelated player. Only use it when
    // there was no selected player, never after Quit or denied Automation.
    if (!app) {
        if (!current && action != 4) mediaKey(action);
        return;
    }
    double position = fmax(0, fmin(value, current.duration));
    revision++;
    unsigned session = lifecycle;
    dispatch_async(mediaQueue, ^{
        if (session != lifecycle) return;
        AE *target = permitted(app, YES); // Only a user action can prompt.
        if (session != lifecycle) return;
        if (target && action == 4) {
            sendEvent(target, kAECoreSuite, kAESetData, property('pPos', nil), [AE descriptorWithDouble:position]);
        } else if (target) {
            OSType suite = [app.bundleIdentifier isEqual:music] ? 'hook' : 'spfy';
            OSType command = action == 1 ? 'Prev' : action == 2 ? 'PlPs' : 'Next';
            sendEvent(target, suite, command, nil, nil);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (session != lifecycle) return;
            nextSample = 0;
            INMediaRefresh();
        });
    });
}
