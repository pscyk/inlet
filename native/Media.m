#import "Media.h"
#import <CoreServices/CoreServices.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <ImageIO/ImageIO.h>

static NSString *const music = @"com.apple.Music";
static NSString *const spotify = @"com.spotify.client";
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

// Snapshots are immutable once handed to the main thread. Interpolate the
// playhead between samples, so animating the island never talks to a player.
@interface INTrack : NSObject
@property(copy) NSString *source, *title, *artist;
@property BOOL playing, checkedArt;
@property double position, duration, timestamp;
@property(strong) NSImage *art;
@end
@implementation INTrack
@end

static INTrack *current;
static dispatch_queue_t mediaQueue;
static BOOL sampling;
static double nextSample;
static NSUInteger revision;

static double elapsed(INTrack *track) {
    double t = track.position + (track.playing ? now() - track.timestamp : 0);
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
        if (selected) { current = nil; revision++; nextSample = 0; }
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

void INMediaStart(void) {
    if (mediaQueue) return;
    mediaQueue = dispatch_queue_create("inlet.players", DISPATCH_QUEUE_SERIAL);
    NSDictionary *sources = @{@"com.apple.Music.playerInfo": music,
                              @"com.spotify.client.PlaybackStateChanged": spotify};
    for (NSString *name in sources) {
        [NSDistributedNotificationCenter.defaultCenter addObserverForName:name object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                receive(sources[name], note.userInfo);
            }];
    }
    INMediaRefresh();
}

void INMediaRefresh(void) {
    if (current && !running(current.source)) { current = nil; revision++; nextSample = 0; }
    if (sampling || now() < nextSample) return;
    NSRunningApplication *first = running(current.source ?: music);
    NSRunningApplication *second = running([current.source isEqual:spotify] ? music : spotify);
    if (!first && !second) return;
    sampling = YES;
    NSUInteger token = revision;
    INTrack *last = current;
    dispatch_async(mediaQueue, ^{
        INTrack *result = sample(first, last) ?: last;
        if (!result.playing && second) {
            INTrack *other = sample(second, nil);
            if (other.playing || (!result.source && other.source)) result = other;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            sampling = NO;
            if (revision != token) return; // A notification or click won the race.
            current = result.source ? result : nil;
            nextSample = now() + (current.playing ? 5 : 12);
        });
    });
}

NSString *INMediaText(int field) {
    if (field == 0) return current.title ?: @"";
    if (field == 1) return current.artist ?: @"";
    if (field == 2 && current) return [current.source isEqual:music] ? @"Music" : @"Spotify";
    return @"";
}

NSImage *INMediaArt(void) { return current.art; }

double INMediaValue(int field) {
    switch (field) {
        case 0: return current.playing;
        case 1: return elapsed(current);
        case 2: return current.duration;
        case 3: return current != nil;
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

void INMediaAction(int action, double value) {
    if (action < 1 || action > 5) return;
    NSRunningApplication *app = current ? running(current.source) : running(spotify) ?: running(music);
    if (action == 5) {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        NSURL *url = app.bundleURL ?: [workspace URLForApplicationWithBundleIdentifier:music];
        if (url) [workspace openApplicationAtURL:url configuration:NSWorkspaceOpenConfiguration.configuration
                               completionHandler:nil];
        return;
    }
    if (action == 4 && (!current || !isfinite(value))) return;
    // A global media key can control an unrelated player. Only use it when
    // there was no selected player, never after Quit or denied Automation.
    if (!app) {
        if (!current && action != 4) mediaKey(action);
        return;
    }
    double position = fmax(0, fmin(value, current.duration));
    revision++;
    dispatch_async(mediaQueue, ^{
        AE *target = permitted(app, YES); // Only a user action can prompt.
        if (target && action == 4) {
            sendEvent(target, kAECoreSuite, kAESetData, property('pPos', nil), [AE descriptorWithDouble:position]);
        } else if (target) {
            OSType suite = [app.bundleIdentifier isEqual:music] ? 'hook' : 'spfy';
            OSType command = action == 1 ? 'Prev' : action == 2 ? 'PlPs' : 'Next';
            sendEvent(target, suite, command, nil, nil);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            nextSample = 0;
            INMediaRefresh();
        });
    });
}
