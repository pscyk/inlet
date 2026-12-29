#import <AppKit/AppKit.h>

// Main thread only. The drawing pass registers clickable controls in tab order.
// Rectangles and activation points use the content view's top-left origin.
void INAccessBegin(void);
int INAccessItem(const void *label, size_t count, double x, double y, double w, double h, uint64_t identity);
void INAccessSlider(double value, double maximum, double step, const void *label, size_t count);
void INAccessSelection(int selected);
void INAccessEnd(NSView *view);
NSArray *INAccessChildren(void);
BOOL INAccessKey(NSEvent *event);
void INAccessReset(void);

// Implemented by the panel host, which routes activation through Blood hit testing.
void INAccessClick(double x, double y);
