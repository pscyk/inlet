// Read on the main thread. Core Audio and IOKit callbacks only invalidate the
// snapshot, so bursts of notifications never cause a burst of device queries.
#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioHardwareService.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import <dlfcn.h>

enum {
    Volume, Mute, Brightness, Battery, ExternalPower, Charging,
    CapsLock, OutputRevision, Headphones, SensorCount
};
static double values[SensorCount] = { -1, -1, -1, -1, -1, -1, -1, 0, -1 };
static NSString *outputName;
static AudioDeviceID output;
static BOOL volumeOnly;
static Float32 previousLevel;
static BOOL audioDirty = YES, powerDirty = YES, displayDirty = YES;
static CFAbsoluteTime nextAudioCheck, nextPowerCheck;
static CGDirectDisplayID internalDisplay;
static int (*readBrightness)(CGDirectDisplayID, float *);

typedef AudioObjectPropertyAddress Property;
static const Property defaultOut = {
    kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 0
};
static const Property volume = {
    kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, 0
};
static const Property mute = { kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, 0 };
static const Property name = { kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, 0 };

static BOOL readProperty(AudioObjectID device, Property key, void *result, UInt32 size) {
    UInt32 count = size;
    return device && AudioObjectGetPropertyData(device, &key, 0, NULL, &count, result) == noErr
        && count == size;
}

static BOOL writable(Property key) {
    Boolean value = false;
    return output && AudioObjectIsPropertySettable(output, &key, &value) == noErr && value;
}

static void (^const invalidateAudio)(UInt32, const Property *) = ^(__unused UInt32 n, __unused const Property *keys) {
    audioDirty = YES;
};

static void observeOutput(AudioDeviceID device, BOOL listen) {
    if (!device) return;
    const Property keys[] = {volume, mute, name};
    for (size_t i = 0; i < sizeof(keys) / sizeof(*keys); ++i) {
        if (listen) {
            AudioObjectAddPropertyListenerBlock(device, &keys[i], dispatch_get_main_queue(), invalidateAudio);
        } else {
            AudioObjectRemovePropertyListenerBlock(device, &keys[i], dispatch_get_main_queue(), invalidateAudio);
        }
    }
}

static BOOL isHeadphoneRoute(NSString *label) {
    Property streams = { kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput, 0 };
    Property terminal = { kAudioStreamPropertyTerminalType, kAudioObjectPropertyScopeGlobal, 0 };
    AudioStreamID ids[16];
    UInt32 size = sizeof(ids);
    if (AudioObjectGetPropertyData(output, &streams, 0, NULL, &size, ids) == noErr) {
        for (size_t i = 0; i < size / sizeof(*ids); ++i) {
            UInt32 type;
            if (readProperty(ids[i], terminal, &type, sizeof(type))
                && type == kAudioStreamTerminalTypeHeadphones) return YES;
        }
    }
    // Some USB and Bluetooth drivers expose only a generic terminal type.
    for (NSString *hint in @[@"AirPods", @"EarPods", @"headphone", @"headset", @"earbuds"]) {
        if ([label localizedCaseInsensitiveContainsString:hint]) return YES;
    }
    return NO;
}

static void refreshAudio(void) {
    audioDirty = NO;
    AudioDeviceID device = kAudioObjectUnknown;
    readProperty(kAudioObjectSystemObject, defaultOut, &device, sizeof(device));
    BOOL changed = device != output;
    if (changed) {
        observeOutput(output, NO);
        output = device;
        observeOutput(output, YES);
    }
    CFStringRef label = NULL;
    readProperty(output, name, &label, sizeof(label));
    NSString *currentName = CFBridgingRelease(label) ?: @"";
    if (changed || ![currentName isEqualToString:outputName]) {
        previousLevel = 0;
        outputName = currentName;
        values[OutputRevision]++;
        values[Headphones] = output ? isHeadphoneRoute(outputName) : -1;
    }
    Float32 level;
    UInt32 muted;
    values[Volume] = readProperty(output, volume, &level, sizeof(level)) && isfinite(level) && writable(volume)
        ? fmin(1, fmax(0, level)) : -1;
    BOOL hasMute = readProperty(output, mute, &muted, sizeof(muted));
    volumeOnly = values[Volume] >= 0 && (!hasMute || (!muted && !writable(mute)));
    if (volumeOnly) {
        if (values[Volume] > 0) previousLevel = values[Volume];
        values[Mute] = values[Volume] == 0;
    } else {
        previousLevel = 0;
        values[Mute] = hasMute ? (muted != 0) : -1;
    }
}

static void invalidatePower(__unused void *context) {
    powerDirty = YES;
}

static void refreshPower(void) {
    powerDirty = NO;
    values[Battery] = values[ExternalPower] = values[Charging] = -1;
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    if (!info) return;
    NSArray *sources = CFBridgingRelease(IOPSCopyPowerSourcesList(info));
    for (id source in sources) {
        NSDictionary *p = (__bridge NSDictionary *)IOPSGetPowerSourceDescription(info, (__bridge CFTypeRef)source);
        if (![p[@kIOPSTypeKey] isEqual:@kIOPSInternalBatteryType] || ![p[@kIOPSIsPresentKey] boolValue]) continue;
        double max = [p[@kIOPSMaxCapacityKey] doubleValue];
        if (max > 0 && p[@kIOPSCurrentCapacityKey]) {
            values[Battery] = fmin(1, fmax(0, [p[@kIOPSCurrentCapacityKey] doubleValue] / max));
        }
        if (p[@kIOPSPowerSourceStateKey]) values[ExternalPower] = [p[@kIOPSPowerSourceStateKey] isEqual:@kIOPSACPowerValue];
        if (p[@kIOPSIsChargingKey]) values[Charging] = [p[@kIOPSIsChargingKey] boolValue];
        break;
    }
    CFRelease(info);
}

void INSensorsRefresh(void) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    // Periodic recovery for route drivers that omit change notifications.
    if (audioDirty || now >= nextAudioCheck) {
        refreshAudio();
        nextAudioCheck = now + 2;
    }
    if (powerDirty || now >= nextPowerCheck) {
        refreshPower();
        nextPowerCheck = now + 30;
    }
    if (displayDirty) {
        displayDirty = NO;
        internalDisplay = 0;
        CGDirectDisplayID ids[16];
        uint32_t count = 0;
        if (CGGetOnlineDisplayList(16, ids, &count) == kCGErrorSuccess) {
            for (uint32_t i = 0; i < count; ++i) {
                if (CGDisplayIsBuiltin(ids[i])) { internalDisplay = ids[i]; break; }
            }
        }
    }
    float level;
    values[Brightness] = internalDisplay && readBrightness && readBrightness(internalDisplay, &level) == 0
        && level >= 0 && level <= 1 ? level : -1;
    values[CapsLock] = (NSEvent.modifierFlags & NSEventModifierFlagCapsLock) != 0;
}

void INSensorsStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &defaultOut, dispatch_get_main_queue(), invalidateAudio);
        CFRunLoopSourceRef source = IOPSNotificationCreateRunLoopSource(invalidatePower, NULL);
        if (source) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
            CFRelease(source);
        }
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                displayDirty = YES;
            }];
        // Optional, private, read-only. Missing symbols simply disable this HUD.
        void *image = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                             RTLD_LAZY | RTLD_LOCAL);
        if (image) readBrightness = dlsym(image, "DisplayServicesGetBrightness");
    });
    INSensorsRefresh();
}

double INSensor(int key) { return key >= 0 && key < SensorCount ? values[key] : -1; }
NSString *INOutputName(void) { return outputName ?: @""; }

static BOOL writeProperty(Property key, const void *value, UInt32 size) {
    if (!output || AudioObjectSetPropertyData(output, &key, 0, NULL, size, value) != noErr) return NO;
    audioDirty = YES;
    return YES;
}

static void applyVolume(Float32 level) {
    if (level != values[Volume] && !writeProperty(volume, &level, sizeof(level))) return;
    values[Volume] = level;
    if (volumeOnly) {
        if (level > 0) previousLevel = level;
        values[Mute] = level == 0;
    } else if (level > 0 && values[Mute] == 1 && writable(mute)) {
        UInt32 off = 0;
        if (writeProperty(mute, &off, sizeof(off))) values[Mute] = 0;
    }
}

void INSetVolume(double value) {
    if (!isfinite(value)) return;
    refreshAudio();
    if (values[Volume] >= 0) applyVolume(fmin(1, fmax(0, value)));
}

void INToggleMute(void) {
    refreshAudio();
    if (values[Mute] < 0) return;
    // Some USB outputs expose a writable volume but no mute switch. Restore
    // only a known level from this route, never a guessed gain or another device's.
    if (volumeOnly) {
        applyVolume(values[Volume] > 0 ? 0 : previousLevel);
        return;
    }
    if (!writable(mute)) return;
    UInt32 state = values[Mute] == 0;
    if (writeProperty(mute, &state, sizeof(state))) values[Mute] = state;
}
