// Render the icon independently at each AppKit icon size, without asset dependencies.
#import <AppKit/AppKit.h>

static NSColor *color(unsigned rgb, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0
                               green:((rgb >> 8) & 255) / 255.0
                                blue:(rgb & 255) / 255.0 alpha:alpha];
}

static void gradient(NSBezierPath *path, NSArray<NSColor *> *colors, CGFloat angle) {
    NSGradient *paint = [[NSGradient alloc] initWithColors:colors];
    [paint drawInBezierPath:path angle:angle];
}

static void glow(unsigned rgb, CGFloat alpha, NSRect box) {
    NSGradient *paint = [[NSGradient alloc] initWithStartingColor:color(rgb, alpha)
                                                     endingColor:color(rgb, 0)];
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *ellipse = [NSAffineTransform transform];
    [ellipse translateXBy:NSMidX(box) yBy:NSMidY(box)];
    [ellipse scaleXBy:NSWidth(box) / 2 yBy:NSHeight(box) / 2];
    [ellipse concat];
    [paint drawFromCenter:NSZeroPoint radius:0 toCenter:NSZeroPoint radius:1 options:0];
    [NSGraphicsContext restoreGraphicsState];
}

static void curve(NSBezierPath *p, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2,
                  CGFloat x, CGFloat y) {
    [p curveToPoint:NSMakePoint(x, y) controlPoint1:NSMakePoint(x1, y1)
                                 controlPoint2:NSMakePoint(x2, y2)];
}

static NSBezierPath *tile(void) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(386, 100)];
    for (int corner = 0; corner < 4; ++corner) {
        [p lineToPoint:NSMakePoint(638, 100)];
        curve(p, 748, 100, 804, 101, 864, 160);
        curve(p, 923, 220, 924, 276, 924, 386);
        NSAffineTransform *turn = [NSAffineTransform transform];
        [turn translateXBy:512 yBy:512];
        [turn rotateByDegrees:-90];
        [turn translateXBy:-512 yBy:-512];
        [p transformUsingAffineTransform:turn];
    }
    [p closePath];
    return p;
}

static void tide(CGFloat start, CGFloat c1, CGFloat c2, CGFloat end,
                 unsigned left, unsigned center, unsigned right) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(80, start)];
    curve(p, 380, c1, 660, c2, 944, end);
    [p lineToPoint:NSMakePoint(944, 940)];
    [p lineToPoint:NSMakePoint(80, 940)];
    [p closePath];
    gradient(p, @[color(left, 1), color(center, 1), color(right, 1)], 15);
    [color(0xffedcb, 0.28) setStroke];
    p.lineWidth = 3;
    [p stroke];
}

static void draw(CGFloat scale) {
    NSBezierPath *base = tile();
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = color(0, 0.35);
    shadow.shadowBlurRadius = 24 * scale;
    shadow.shadowOffset = NSMakeSize(0, -13 * scale);
    [shadow set];
    [NSColor.blackColor setFill];
    [base fill];
    [NSGraphicsContext restoreGraphicsState];

    [base addClip];
    gradient(base, @[color(0x242329, 1), color(0x31202a, 1), color(0xfa7240, 1)], 90);
    glow(0xea4b2b, 0.8, NSMakeRect(-164, 110, 1352, 790));
    glow(0xffb558, 1, NSMakeRect(54, 234, 916, 508));
    glow(0xffefac, 1, NSMakeRect(102, 318, 820, 302));

    tide(492, 314, 692, 484, 0xf76437, 0xffc567, 0xef4e38);
    tide(576, 785, 344, 468, 0xc33136, 0xff8052, 0xffaf65);
    tide(557, 419, 856, 598, 0xff8a58, 0xd1323b, 0x803047);
    tide(718, 864, 464, 572, 0x6a2344, 0xaa2347, 0xfe5a46);
    tide(635, 574, 952, 728, 0xbd3549, 0x411c3e, 0x281839);
    tide(786, 936, 684, 680, 0x23172e, 0x361b39, 0x7f2442);

    NSBezierPath *island = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(280, 268, 464, 150)
                                                          xRadius:75 yRadius:75];
    [color(0xffca8b, 0.35) setStroke];
    island.lineWidth = 7;
    [island stroke];
    gradient(island, @[color(0x0e0d13, 1), color(0x05050b, 1)], 90);
    [color(0xffffff, 0.19) setStroke];
    base.lineWidth = 8;
    [base stroke];
}

static BOOL render(NSString *directory, NSInteger points, NSInteger factor) {
    NSInteger pixels = points * factor;
    NSBitmapImageRep *bmp = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:pixels pixelsHigh:pixels bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bmp];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:0 yBy:pixels];
    [transform scaleXBy:pixels / 1024.0 yBy:-pixels / 1024.0];
    [transform concat];
    draw(pixels / 1024.0);
    [NSGraphicsContext restoreGraphicsState];
    NSString *name = [NSString stringWithFormat:@"icon_%ldx%ld%@.png", (long)points,
                      (long)points, factor == 2 ? @"@2x" : @""];
    NSData *png = [bmp representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:[directory stringByAppendingPathComponent:name] atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 2;
        for (NSNumber *size in @[@16, @32, @128, @256, @512]) {
            for (int factor = 1; factor <= 2; factor++) {
                if (!render(@(argv[1]), size.integerValue, factor)) return 1;
            }
        }
    }
    return 0;
}
