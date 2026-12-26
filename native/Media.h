#import <AppKit/AppKit.h>

// Main thread only. Time values and seek destinations are in seconds.
void INMediaStart(void);
void INMediaRefresh(void);
NSString *INMediaText(int field); // 0 title, 1 artist, 2 source
NSImage *INMediaArt(void);
NSImage *INMediaCover(void);
double INMediaValue(int field);   // 0 playing, 1 elapsed, 2 duration, 3 has session
void INMediaAction(int action, double value); // 1 previous, 2 toggle, 3 next, 4 seek, 5 open
void INMediaStop(void);
uint64_t INMediaUpdates(void);
