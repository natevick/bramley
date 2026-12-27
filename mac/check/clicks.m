#import <AppKit/AppKit.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>

void bramley_right_button(uint64_t host);
void bramley_rest_with(int32_t (*wait)(int32_t, int32_t));

NSEvent *(*blood_ui_next)(NSDate *);

typedef struct { uint64_t kind, mods; int64_t a, b; } Seen;

static Seen seen[16];
static int count;
static int reached;

uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b) {
    if (host == 7 && count < 16) seen[count++] = (Seen){ kind, mods, a, b };
    return 1;
}

@interface Page : NSWindow
@end

@implementation Page
- (void)sendEvent:(NSEvent *)e {
    if (e.type == NSEventTypeLeftMouseDown) reached++;
}
@end

static void click(NSWindow *w, NSEventType type, NSEventModifierFlags flags, NSPoint at) {
    count = 0;
    reached = 0;
    NSEvent *e = [NSEvent mouseEventWithType:type location:at modifierFlags:flags timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
    [NSApp postEvent:e atStart:YES];
    NSEvent *got = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:1] inMode:NSDefaultRunLoopMode dequeue:YES];
    if (got) [NSApp sendEvent:got];
}

static int menu_at(int64_t x, int64_t y) {
    return count == 2 && seen[0].kind == 3 && seen[0].a == x * 16 && seen[0].b == y * 16 && seen[1].kind == 4 && seen[1].mods == (1u << 16) && seen[1].a == x * 16 && seen[1].b == y * 16;
}

static int lent, slice_ms;

static int32_t lend(int32_t fd, int32_t ms) {
    struct pollfd p = {.fd = fd, .events = POLLIN};
    lent++;
    if (!slice_ms) return poll(&p, 1, ms);
    int ready = 0;
    for (int left = ms; left > 0 && ready == 0; left -= slice_ms) ready = poll(&p, 1, slice_ms);
    return ready;
}

static NSEvent *rest_for(double s, double *took) {
    NSDate *from = NSDate.date;
    NSEvent *e = blood_ui_next([NSDate dateWithTimeIntervalSinceNow:s]);
    *took = -from.timeIntervalSinceNow;
    return e;
}

static void knock(NSWindow *w, double after) {
    NSInteger number = w.windowNumber;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(after * NSEC_PER_SEC)), dispatch_get_global_queue(0, 0), ^{
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:number context:nil subtype:77 data1:0 data2:0] atStart:NO];
    });
}

static int bad;

static void want(const char *what, int ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) bad = 1;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *w = [[Page alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        w.contentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
        [NSApp finishLaunching];
        bramley_right_button(7);
        click(w, NSEventTypeRightMouseDown, 0, NSMakePoint(40, 250));
        want("a right-click opens the menu where it lands", menu_at(40, 50));
        click(w, NSEventTypeLeftMouseDown, NSEventModifierFlagControl, NSMakePoint(100, 100));
        want("a ctrl-click opens the menu where it lands", menu_at(100, 200));
        want("a ctrl-click does not also press the song", reached == 0);
        click(w, NSEventTypeLeftMouseDown, 0, NSMakePoint(100, 100));
        want("a plain click opens nothing and reaches the page", count == 0 && reached == 1);
        click(w, NSEventTypeLeftMouseDown, NSEventModifierFlagCommand, NSMakePoint(100, 100));
        want("a Cmd-click opens nothing", count == 0);
        click(w, NSEventTypeRightMouseDown, 0, NSMakePoint(40, 310));
        want("a right-click on the title bar opens nothing", count == 0);
        bramley_right_button(7);
        click(w, NSEventTypeRightMouseDown, 0, NSMakePoint(40, 250));
        want("a second window start does not double the menu", count == 2);
        NSDate *quiet = [NSDate dateWithTimeIntervalSinceNow:0.5];
        while (quiet.timeIntervalSinceNow > 0) [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:quiet inMode:NSDefaultRunLoopMode dequeue:YES];
        bramley_rest_with(lend);
        want("the window's wait is handed over", blood_ui_next != NULL);
        for (int sliced = 0; blood_ui_next && sliced < 2; sliced++) {
            double took = 0;
            slice_ms = sliced ? 50 : 0;
            lent = 0;
            knock(w, 0.3);
            NSEvent *e = rest_for(3, &took);
            want("a waiting window gets the event when it comes", e.subtype == 77 && took > 0.25 && took < 0.45);
            want("the wait was lent once", lent == 1);
            e = rest_for(0.3, &took);
            want("a wait with nothing to get ends on time", !e && took > 0.25 && took < 0.45);
            struct pollfd none = {.fd = -1};
            NSDate *from = NSDate.date;
            int ready = poll(&none, 1, 100);
            want("any other poll on this thread is the system's", ready == 0 && -from.timeIntervalSinceNow > 0.09 && -from.timeIntervalSinceNow < 0.25);
        }
    }
    return bad;
}
