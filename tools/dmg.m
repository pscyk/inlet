// Finder installer artwork and layout. No Finder automation or third-party build tools.
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <libkern/OSByteOrder.h>

enum { width = 640, height = 376, appX = 151, folderX = width - appX, rowY = 186 };

static NSColor *color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0
                                blue:(rgb & 255) / 255.0 alpha:1];
}

static void label(NSString *text, CGFloat y, CGFloat size, NSFontWeight weight, unsigned rgb) {
    NSDictionary *style = @{NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight],
                            NSForegroundColorAttributeName: color(rgb)};
    CGFloat x = (width - [text sizeWithAttributes:style].width) / 2;
    [text drawAtPoint:NSMakePoint(round(x), y) withAttributes:style];
}

static void tide(CGFloat start, CGFloat c1, CGFloat c2, CGFloat end, unsigned left, unsigned right) {
    NSBezierPath *wave = [NSBezierPath bezierPath];
    [wave moveToPoint:NSMakePoint(0, start)];
    [wave curveToPoint:NSMakePoint(width, end) controlPoint1:NSMakePoint(220, c1)
                                         controlPoint2:NSMakePoint(420, c2)];
    [wave lineToPoint:NSMakePoint(width, height)];
    [wave lineToPoint:NSMakePoint(0, height)];
    [wave closePath];
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:color(left) endingColor:color(right)];
    [gradient drawInBezierPath:wave angle:0];
}

static NSBitmapImageRep *artwork(NSInteger scale) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:width * scale pixelsHigh:height * scale bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:0 yBy:height * scale];
    [transform scaleXBy:scale yBy:-scale];
    [transform concat];
    // AppKit text needs a flipped context for the top-left origin.
    NSGraphicsContext.currentContext = [NSGraphicsContext
        graphicsContextWithCGContext:NSGraphicsContext.currentContext.CGContext flipped:YES];
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:color(0xfffbf6) endingColor:color(0xffdfbb)];
    [sky drawInRect:NSMakeRect(0, 0, width, height) angle:90];
    label(@"Install Inlet", 34, 29, NSFontWeightBold, 0x34212a);
    label(@"Drag Inlet to Applications.", 74, 15, NSFontWeightMedium, 0x775146);

    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(274, rowY)];
    [arrow lineToPoint:NSMakePoint(366, rowY)];
    [arrow moveToPoint:NSMakePoint(351, rowY - 15)];
    [arrow lineToPoint:NSMakePoint(366, rowY)];
    [arrow lineToPoint:NSMakePoint(351, rowY + 15)];
    arrow.lineWidth = 5;
    arrow.lineCapStyle = NSLineCapStyleRound;
    arrow.lineJoinStyle = NSLineJoinStyleRound;
    [color(0xd45734) setStroke];
    [arrow stroke];

    tide(311, 237, 374, 296, 0xffb573, 0xffda8a);
    tide(336, 393, 248, 296, 0xe2433c, 0xffab60);
    tide(316, 286, 430, 337, 0xff8651, 0xba304a);
    tide(374, 411, 295, 327, 0x602141, 0xf64f41);
    tide(340, 314, 433, 366, 0xb83046, 0x271732);
    [NSGraphicsContext restoreGraphicsState];
    rep.size = NSMakeSize(width, height);
    return rep;
}

// Finder's icvp stores a version 2 Alias Record. Keep the volume-relative path and
// catalog IDs. Replace the build volume path (19) with the normal Finder mount
// path and omit the original disk image alias (20) and home path prefix (21).
static NSData *imageAlias(NSString *path) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    AliasHandle alias = NULL;
    if (FSNewAliasFromPath(NULL, path.fileSystemRepresentation, 0, &alias, NULL) != noErr) return nil;
    NSData *record = [NSData dataWithBytes:*alias length:GetAliasSize(alias)];
    DisposeHandle((Handle)alias);
#pragma clang diagnostic pop
    const uint8_t *bytes = record.bytes;
    if (record.length < 154 || OSReadBigInt16(bytes, 6) != 2) return nil;
    NSMutableData *clean = [[record subdataWithRange:NSMakeRange(0, 150)] mutableCopy];
    for (NSUInteger offset = 150; offset + 4 <= record.length;) {
        uint16_t tag = OSReadBigInt16(bytes, offset);
        NSUInteger size = 4 + OSReadBigInt16(bytes, offset + 2);
        size += size & 1;
        if (offset + size > record.length) return nil;
        if (tag == 0xffff) [clean appendBytes:"\x00\x13\x00\x0e/Volumes/Inlet" length:18];
        if (tag != 19 && tag != 20 && tag != 21) [clean appendBytes:bytes + offset length:size];
        if (tag == 0xffff) {
            OSWriteBigInt16(clean.mutableBytes, 4, (uint16_t)clean.length);
            return clean;
        }
        offset += size;
    }
    return nil;
}

// A fixed, single-leaf Finder database for this volume. See the format notes at
// https://metacpan.org/dist/Mac-Finder-DSStore/view/DSStoreFormat.pod
static void word(NSMutableData *out, uint32_t number) {
    uint32_t value = OSSwapHostToBigInt32(number);
    [out appendBytes:&value length:4];
}

static void key(NSMutableData *out, NSString *file, const char *codeAndType) {
    word(out, (uint32_t)file.length);
    [out appendData:[file dataUsingEncoding:NSUTF16BigEndianStringEncoding]];
    [out appendBytes:codeAndType length:8];
}

static void plist(NSMutableData *out, const char *code, NSDictionary *settings) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:settings
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    key(out, @".", code);
    word(out, (uint32_t)data.length);
    [out appendData:data];
}

static void position(NSMutableData *out, NSString *file, uint32_t x) {
    key(out, file, "Ilocblob");
    word(out, 16);
    word(out, x);
    word(out, rowY);
    word(out, 0xffffffff);
    word(out, 0xffff0000);
}

static NSData *layout(NSData *alias) {
    // Buddy allocator offsets exclude the initial 4 bytes. Address low bits encode
    // log2(block size). Block 0 holds the allocator, 1 the tree header, 2 its leaf.
    NSMutableData *out = [NSMutableData data];
    word(out, 1);
    [out appendBytes:"Bud1" length:4];
    word(out, 2048); word(out, 2048); word(out, 2048);
    out.length = 4 + 32;
    word(out, 2); word(out, 1); word(out, 6); word(out, 1); word(out, 4096);
    out.length = 4 + 2048;
    word(out, 3); word(out, 0);
    word(out, 2048 | 11); word(out, 32 | 5); word(out, 4096 | 12);
    [out increaseLengthBy:253 * 4];  // address table, padded to 256 entries
    word(out, 1);
    [out appendBytes:"\x04" "DSDB" length:5];
    word(out, 1);
    for (unsigned i = 0; i < 32; i++) {
        BOOL available = (i >= 6 && i <= 10) || (i >= 13 && i <= 30);
        word(out, available);
        if (available) word(out, 1u << i);
    }

    out.length = 4 + 4096;
    word(out, 0); word(out, 6);
    NSString *bounds = [NSString stringWithFormat:@"{{150, 120}, {%d, %d}}", width, height];
    plist(out, "bwspblob", @{@"WindowBounds":bounds, @"ShowSidebar":@NO, @"ShowTabView":@NO,
        @"ShowToolbar":@NO, @"ShowStatusBar":@NO, @"ShowPathbar":@NO, @"ContainerShowSidebar":@NO,
        @"PreviewPaneVisibility":@NO, @"SidebarWidth":@0});
    plist(out, "icvpblob", @{@"backgroundType":@2, @"backgroundImageAlias":alias,
        @"viewOptionsVersion":@1, @"iconSize":@116.0, @"textSize":@14.0,
        @"showItemInfo":@NO, @"showIconPreview":@YES, @"labelOnBottom":@YES,
        @"arrangeBy":@"none", @"gridSpacing":@100.0, @"gridOffsetX":@0.0,
        @"gridOffsetY":@0.0, @"scrollPositionX":@0.0, @"scrollPositionY":@0.0});
    key(out, @".", "vSrnlong"); word(out, 1);
    key(out, @".", "vstltype"); [out appendBytes:"icnv" length:4];
    position(out, @"Applications", folderX);
    position(out, @"Inlet.app", appX);
    if (out.length > 4 + 8192) return nil;
    out.length = 4 + 8192;
    return out;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 2;
        NSString *dir = @(argv[1]);
        NSString *path = [dir stringByAppendingPathComponent:@".background/Inlet.tiff"];
        NSData *image = [NSBitmapImageRep TIFFRepresentationOfImageRepsInArray:@[artwork(1), artwork(2)]
            usingCompression:NSTIFFCompressionLZW factor:0.0];
        if (![image writeToFile:path atomically:YES]) return 1;
        NSData *alias = imageAlias(path);
        if (!alias || ![layout(alias) writeToFile:[dir stringByAppendingPathComponent:@".DS_Store"]
                                       atomically:YES]) return 1;
        return 0;
    }
}
