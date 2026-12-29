// Exercise the actual host-layer API offscreen, with no audio, TCC or windows.
#import "../native/Paint.m"
#include <assert.h>
static BOOL live;
BOOL INPanelLive(void) { return live; }
NSImage *INMediaArt(void) { return nil; }
NSImage *INMediaCover(void) { return nil; }
void INAccessClick(double x, double y) { (void)x; (void)y; }
void INPresent(CGImageRef image, double w, double h, NSString *tip) {
    (void)image; (void)w; (void)h; (void)tip;
}
int main(void) {
    @autoreleasepool {
        CALayer *root = CALayer.layer;
        INBegin(472, 229);
        assert(!INAnimateWave(402,42,-1));
        INEnd(NULL,0,NULL,0);
        live = YES;
        INBegin(472,229);
        INTranslate(8,38);
        assert(INAnimateWave(402,42,-1));
        INEnd(NULL,0,NULL,0);
        INUpdateWave(root,229);
        CALayer *wave = root.sublayers.firstObject;
        assert(root.sublayers.count == 1 && wave.sublayers.count == 5);
        assert(fabs(wave.position.x - 419.2) < .01 && fabs(wave.position.y - 149) < .01);
        for (CALayer *bar in wave.sublayers) {
            CAKeyframeAnimation *a = (id)[bar animationForKey:@"playback"];
            assert(a.values.count == 25 && a.duration > 0);
            for (NSNumber *v in a.values) assert(v.doubleValue >= 3 && v.doubleValue <= 18);
        }
        INBegin(306,38);
        assert(INAnimateWave(268,19,-1));
        INEnd(NULL,0,NULL,0);
        INUpdateWave(root,38);
        assert(root.sublayers.firstObject == wave && wave.position.y == 19);
        INBegin(306,38);
        INEnd(NULL,0,NULL,0);
        INUpdateWave(root,38);
        assert(!root.sublayers.count);
        puts("PASS: five playback layers, preview fallback, correct positioning, reuse and teardown");
    }
}
