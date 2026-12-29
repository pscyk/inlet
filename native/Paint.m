// Stateless drawing calls from Blood, in top-left points at Retina scale.
#import "Bridge.h"
#import "Access.h"
#import <QuartzCore/QuartzCore.h>
#import "Media.h"

static CGContextRef ctx;
static CGImageRef landscape;
static double width, height;
static CGRect ring;
static NSColor *waveColor;
static CGPoint waveCenter;
static CALayer *waveLayer;
static NSGraphicsContext *previous;
static NSMutableDictionary<NSString *, NSImage *> *symbols;
static int accentColor = 0xff995c, accentShade = 0x462716;
void INPalette(int accent, int shade) {
    if (accent != accentColor) [symbols removeAllObjects];
    accentColor = accent;
    accentShade = shade;
}
static NSColor *color(int rgb) {
    if (rgb == -1) rgb = accentColor;
    if (rgb == -2) rgb = accentShade;
    return [NSColor colorWithSRGBRed:(rgb >> 16 & 255)/255. green:(rgb >> 8 & 255)/255.
        blue:(rgb & 255)/255. alpha:1.0];
}
static NSString *string(const void *bytes, size_t len) {
    return [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] ?: @"";
}
void INBegin(double w, double h) {
    width = w; height = h;
    INAccessBegin();
    ring = CGRectZero;
    waveColor = nil;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    ctx = CGBitmapContextCreate(NULL, 2*w, 2*h, 8, 0, srgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(srgb);
    CGContextTranslateCTM(ctx, 0, h*2);
    CGContextScaleCTM(ctx, 2, -2);
    previous = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
}
static CGImageRef finish(void) {
    NSGraphicsContext.currentContext = previous;
    previous = nil;
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    ctx = NULL;
    return image;
}
void INStoreArt(void) {
    if (landscape) CGImageRelease(landscape);
    landscape = finish();
}
void INRegister(const void *label, size_t count, double x, double y, double w, double h, uint64_t identity) {
    CGRect frame = CGContextConvertRectToDeviceSpace(ctx, CGRectMake(x,y,w,h));
    double left = CGRectGetMinX(frame)/2, top = CGRectGetMinY(frame)/2;
    if (INAccessItem(label,count,left,top,w,h,identity)) ring = CGRectMake(left,top,w,h);
}
void INEnd(const void *tip, size_t tlen, const void *path, size_t plen) {
    if (!CGRectIsEmpty(ring)) {
        CGContextSaveGState(ctx);
        CGContextSetStrokeColorWithColor(ctx,NSColor.keyboardFocusIndicatorColor.CGColor);
        CGContextSetLineWidth(ctx,2);
        CGPathRef path = CGPathCreateWithRoundedRect(CGRectInset(ring,-0.5,-0.5),8,8,NULL);
        CGContextAddPath(ctx,path);
        CGContextStrokePath(ctx);
        CGPathRelease(path);
        CGContextRestoreGState(ctx);
    }
    CGImageRef image = finish();
    if (plen) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if (![png writeToFile:string(path,plen) atomically:YES]) NSLog(@"Could not save %@",string(path,plen));
    }
    INPresent(image, width, height, string(tip,tlen));
    CGImageRelease(image);
}
// The five bars keep moving on the compositor while the app sleeps.
// The Blood painter still draws static bars and deterministic preview frames.
int INAnimateWave(double x, double y, int rgb) {
    if (!INPanelLive()) return 0;
    CGPoint origin = CGContextConvertPointToDeviceSpace(ctx, CGPointMake(x, y));
    waveCenter = CGPointMake(origin.x / 2 + 9.2, origin.y / 2);
    waveColor = color(rgb);
    return 1;
}

void INUpdateWave(CALayer *parent, double h) {
    if (!waveColor) {
        [waveLayer removeFromSuperlayer];
        waveLayer = nil;
        return;
    }
    if (!waveLayer) {
        waveLayer = CALayer.layer;
        waveLayer.bounds = CGRectMake(0, 0, 18.4, 18);
        for (int i = 0; i < 5; i++) {
            CALayer *bar = CALayer.layer;
            bar.bounds = CGRectMake(0, 0, 2.4, 3);
            bar.position = CGPointMake(1.2 + i * 4, 9);
            bar.cornerRadius = 1.2;
            // Animate bounds, so rounded ends stay circular at every height.
            CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"bounds.size.height"];
            NSMutableArray *samples = [NSMutableArray arrayWithCapacity:25];
            for (int frame = 0; frame <= 24; frame++) {
                double phase = M_PI * frame / 24.0 + i * 2.0;
                [samples addObject:@(3.0 + fabs(sin(phase)) * (15.0 - abs(i-2) * 3.5))];
            }
            a.values = samples;
            a.duration = M_PI / 8.0;
            a.repeatCount = HUGE_VALF;
            [bar addAnimation:a forKey:@"playback"];
            [waveLayer addSublayer:bar];
        }
        [parent addSublayer:waveLayer];
    }
    for (CALayer *bar in waveLayer.sublayers) bar.backgroundColor = waveColor.CGColor;
    waveLayer.position = CGPointMake(waveCenter.x, parent.geometryFlipped ? waveCenter.y : h - waveCenter.y);
}

void INPush(void) { CGContextSaveGState(ctx); }
void INPop(void) { CGContextRestoreGState(ctx); }
void INTranslate(double x, double y) { CGContextTranslateCTM(ctx,x,y); }
void INOpacity(double a) { CGContextSetAlpha(ctx, a); }
void INMove(double x, double y) { CGContextMoveToPoint(ctx,x,y); }
void INLine(double x, double y) { CGContextAddLineToPoint(ctx,x,y); }
void INCurve(double a, double b, double c, double d, double x, double y) {
    CGContextAddCurveToPoint(ctx,a,b,c,d,x,y);
}
void INFill(int rgb, int clip) {
    CGContextClosePath(ctx);
    if (clip) {
        CGContextClip(ctx);
        CGContextSetFillColorWithColor(ctx,color(rgb).CGColor);
        CGContextFillRect(ctx,CGContextGetClipBoundingBox(ctx));
    } else {
        CGContextSetFillColorWithColor(ctx,color(rgb).CGColor);
        CGContextFillPath(ctx);
    }
}
static void rounded(double x, double y, double w, double h, double radius) {
    CGRect rect = CGRectMake(x,y,w,h);
    CGPathRef path = CGPathCreateWithRoundedRect(rect,radius,radius,NULL);
    CGContextAddPath(ctx,path);
    CGPathRelease(path);
}
void INRect(double x, double y, double w, double h, double radius, int rgb) {
    if (w <= 0 || h <= 0) return;
    rounded(x,y,w,h,MIN(radius,MIN(w,h)/2));
    CGContextSetFillColorWithColor(ctx,color(rgb).CGColor);
    CGContextFillPath(ctx);
}
void INGradient(double x1, double y1, double x2, double y2, int start, int end, double a, double b) {
    NSArray *stops = @[(__bridge id)[color(start) colorWithAlphaComponent:a].CGColor,
                       (__bridge id)[color(end) colorWithAlphaComponent:b].CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(NULL,(__bridge CFArrayRef)stops,NULL);
    CGContextDrawLinearGradient(ctx,gradient,CGPointMake(x1,y1),CGPointMake(x2,y2),
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
}
void INArc(double x, double y, double radius, double stroke, double fraction, int rgb) {
    if (fraction <= 0) return;
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGContextSetStrokeColorWithColor(ctx,color(rgb).CGColor);
    CGContextSetLineWidth(ctx,stroke);
    CGContextAddArc(ctx,x,y,radius,-M_PI_2,-M_PI_2+2*M_PI*fraction,0);
    CGContextStrokePath(ctx);
}
static NSFont *inletFont(double size, int style) {
    NSFontWeight weights[] = {NSFontWeightRegular,NSFontWeightMedium,NSFontWeightSemibold,NSFontWeightBold};
    NSFont *font = (style & 4) ? [NSFont monospacedDigitSystemFontOfSize:size weight:weights[style&3]]
                               : [NSFont systemFontOfSize:size weight:weights[style&3]];
    if (style & 8) {
        NSFontDescriptor *round = [font.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded];
        if (round) font = [NSFont fontWithDescriptor:round size:size] ?: font;
    }
    return font;
}
double INWidth(const void *bytes, size_t len, double size, int style) {
    return [string(bytes,len) sizeWithAttributes:@{NSFontAttributeName:inletFont(size,style)}].width;
}
void INText(const void *bytes, size_t len, double x, double y, double w, double size, int style, int rgb, int align) {
    if (!len) return;
    NSFont *font = inletFont(size,style);
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    p.alignment = align == 1 ? NSTextAlignmentCenter : (align == 2 ? NSTextAlignmentRight : NSTextAlignmentLeft);
    NSDictionary *attrs = @{NSFontAttributeName:font,NSForegroundColorAttributeName:color(rgb),NSParagraphStyleAttributeName:p};
    CGFloat top = round(2*(y-(font.ascender-font.descender)*.5))*.5;
    [string(bytes,len) drawInRect:NSMakeRect(x,top,w,ceil(size*1.65)) withAttributes:attrs];
}
void INIcon(const void *bytes, size_t len, double x, double y, double size, int rgb) {
    NSString *symbol = string(bytes,len);
    NSString *key = [NSString stringWithFormat:@"%@-%g-%d",symbol,size,rgb];
    if (!symbols) symbols = [NSMutableDictionary new];
    NSImage *image = symbols[key];
    if (!image) {
        NSImageSymbolConfiguration *spec = [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightSemibold];
        spec = [spec configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color(rgb)]]];
        image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] imageWithSymbolConfiguration:spec];
        if (!image) { NSLog(@"Unavailable system symbol %@",symbol); return; }
        symbols[key] = image;
    }
    NSSize s = image.size;
    NSRect box = NSMakeRect(round(2*x-s.width)/2,round(2*y-s.height)/2,s.width,s.height);
    [image drawInRect:box fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}
// 0 landscape, 1 square cover or app icon, 2 cover backdrop, 3 landscape backdrop.
// An app icon is useful as a badge, but should never be stretched into art.
int INImage(int kind, double x, double y, double w, double h, double radius) {
    NSImage *cover = kind == 2 ? INMediaCover() : kind == 1 ? INMediaArt() : nil;
    if (kind == 1 && !cover) return 0;
    INPush();
    rounded(x,y,w,h,radius);
    CGContextClip(ctx);
    if (cover && cover.size.width > 0 && cover.size.height > 0) {
        double scale = MAX(w / cover.size.width,h / cover.size.height);
        NSRect crop = NSMakeRect((cover.size.width-w/scale)/2, (cover.size.height-h/scale)/2,
                                  w/scale, h/scale);
        [cover drawInRect:NSMakeRect(x,y,w,h) fromRect:crop operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    } else if (landscape) {
        INPush();
        double imageH = kind >= 2 ? MAX(h, w * CGImageGetHeight(landscape) / CGImageGetWidth(landscape)) : h;
        CGContextTranslateCTM(ctx,x,y+(h+imageH)*0.5);
        CGContextScaleCTM(ctx,1,-1);
        CGContextDrawImage(ctx,CGRectMake(0,0,w,imageH),landscape);
        INPop();
    }
    if (kind >= 2) {
        // Keep the image bright near the right third. Shade the title and bars.
        INGradient(x+w*0.40, y, x+w*0.79, y, 0x080711, 0x080711, cover ? 0.79 : 0.48, 0.02);
        INGradient(x+w*0.76, y, x+w*0.97, y, 0x06050b, 0x06050b, 0, 0.82);
    }
    INPop();
    return 1;
}
