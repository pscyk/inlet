// Read only synthetic previews and the Finder layout in this project's installer.
#import <AppKit/AppKit.h>
#import <libkern/OSByteOrder.h>

static void require(BOOL value, NSString *message) {
    if (!value) {
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
        exit(1);
    }
}

static void inspectPreviews(NSString *directory) {
    NSArray *compact = @[@"idle", @"countdown", @"volume", @"brightness", @"audio", @"complete",
                         @"caps-lock", @"power", @"pill", @"upcoming-cue", @"skip"];
    NSArray *expanded = @[@"today", @"timer", @"calendar", @"player", @"now-playing", @"track",
                          @"floating", @"intro", @"upcoming", @"finished-pinned", @"floating-track", @"scene-1", @"scene-2", @"scene-3", @"scene-player",
                          @"settings", @"settings-1", @"settings-2", @"settings-3"];
    for (NSString *name in [compact arrayByAddingObjectsFromArray:expanded]) {
        @autoreleasepool {
            NSString *file = [directory stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
            NSBitmapImageRep *im = [[NSBitmapImageRep alloc] initWithData:[NSData dataWithContentsOfFile:file]];
            NSInteger w = im.pixelsWide, h = im.pixelsHigh;
            BOOL small = [compact containsObject:name];
            require(im && im.hasAlpha && w >= h && (small ? (h >= 48 && h <= 96) : h > 96), file);
            // Broad shape checks survive font, date, locale and color changes.
            NSUInteger transparent = 0, lit = 0, dark = 0;
            for (NSInteger y = 0; y < h; y += 6) {
                for (NSInteger x = 0; x < w; x += 6) {
                    NSColor *c = [[im colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                    if (c.alphaComponent < .05) ++transparent;
                    else if (c.brightnessComponent > .45) ++lit;
                    else ++dark;
                }
            }
            require(transparent && lit && dark, [@"Blank or unmasked preview " stringByAppendingString:file]);
        }
    }
    puts("PASS: decoded compact alerts, both display shapes, tabs, settings and theme previews");
}

// Read only this builder's fixed .DS_Store blob records. The four bytes before
// each embedded binary plist give its length, in network order.
static NSDictionary *finderOptions(NSData *data, NSString *key) {
    NSData *tag = [[key stringByAppendingString:@"blob"] dataUsingEncoding:NSASCIIStringEncoding];
    NSRange match = [data rangeOfData:tag options:0 range:NSMakeRange(0, data.length)];
    require(match.location != NSNotFound && NSMaxRange(match) + 4 <= data.length, key);
    NSUInteger start = NSMaxRange(match);
    uint32_t size = OSReadBigInt32(data.bytes, start);
    require(start + 4 + size <= data.length, key);
    NSData *blob = [data subdataWithRange:NSMakeRange(start + 4, size)];
    NSDictionary *result = [NSPropertyListSerialization propertyListWithData:blob options:0 format:nil error:nil];
    require([result isKindOfClass:NSDictionary.class], key);
    return result;
}

static NSPoint iconCenter(NSData *data, NSString *name) {
    NSMutableData *prefix = [[name dataUsingEncoding:NSUTF16BigEndianStringEncoding] mutableCopy];
    [prefix appendBytes:"Ilocblob" length:8];
    NSRange match = [data rangeOfData:prefix options:0 range:NSMakeRange(0, data.length)];
    require(match.location != NSNotFound && NSMaxRange(match) + 20 <= data.length, name);
    NSUInteger start = NSMaxRange(match);
    require(OSReadBigInt32(data.bytes, start) == 16, name);
    return NSMakePoint(OSReadBigInt32(data.bytes, start + 4), OSReadBigInt32(data.bytes, start + 8));
}

static void inspectInstaller(NSString *volume) {
    NSData *data = [NSData dataWithContentsOfFile:[volume stringByAppendingPathComponent:@".DS_Store"]];
    require(data.length > 0, @"Missing Finder settings");
    NSDictionary *window = finderOptions(data, @"bwsp");
    NSDictionary *icons = finderOptions(data, @"icvp");
    NSSize size = NSRectFromString(window[@"WindowBounds"]).size;
    double diameter = [icons[@"iconSize"] doubleValue];
    NSPoint app = iconCenter(data, @"Inlet.app"), apps = iconCenter(data, @"Applications");
    require(diameter > 0 && app.x > diameter / 2 && apps.x + diameter / 2 < size.width &&
        app.y == apps.y && app.y > diameter / 2 && app.y + diameter / 2 + 20 < size.height &&
        apps.x - app.x > diameter, @"Invalid drag-to-Applications layout");
    NSData *alias = icons[@"backgroundImageAlias"];
    require([alias isKindOfClass:NSData.class] && alias.length > 0, @"Missing background alias");
    // Finder uses a Carbon alias here. Convert it to a bookmark without bringing up Finder.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSData *bookmark = CFBridgingRelease(CFURLCreateBookmarkDataFromAliasRecord(NULL, (__bridge CFDataRef)alias));
#pragma clang diagnostic pop
    require(bookmark != nil, @"Invalid background alias");
    NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark
        options:NSURLBookmarkResolutionWithoutMounting | NSURLBookmarkResolutionWithoutUI
        relativeToURL:nil bookmarkDataIsStale:NULL error:nil];
    NSString *path = [volume stringByAppendingPathComponent:@".background/Inlet.tiff"];
    require([url.path.stringByResolvingSymlinksInPath isEqualToString:path.stringByResolvingSymlinksInPath], @"Background alias points outside installer");
    NSArray *images = [NSBitmapImageRep imageRepsWithContentsOfFile:path];
    BOOL standard = NO, retina = NO;
    for (NSBitmapImageRep *im in images) {
        require(NSEqualSizes(im.size, size), @"Background and Finder window sizes disagree");
        if (im.pixelsWide == size.width && im.pixelsHigh == size.height) standard = YES;
        if (im.pixelsWide == 2 * size.width && im.pixelsHigh == 2 * size.height) retina = YES;
    }
    require(standard && retina, @"Missing 1x or 2x installer artwork");
    puts("PASS: installer icon positions, remounted Finder alias and both artwork resolutions");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) return 2;
        if (!strcmp(argv[1], "previews")) inspectPreviews(@(argv[2]));
        else if (!strcmp(argv[1], "installer")) inspectInstaller(@(argv[2]));
        else return 2;
    }
}
