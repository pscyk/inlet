#pragma once
#import <AppKit/AppKit.h>

typedef struct {
    double now, x, y, delta, notch, bar;
    int32_t kind, reduced;
} INEvent;
BOOL INPanelLive(void);
void INUpdateWave(CALayer *layer, double height);
void INPresent(CGImageRef image, double w, double h, NSString *tip);
