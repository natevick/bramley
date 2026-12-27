#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>

enum { MOVE = 3, PRESS = 4, RIGHT = 1 << 16 };

uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);

__attribute__((used, retain)) static const char LINKED[] = "bramley-linked:macos-player";

const char *bramley_renderer(void) { return "Bramley (processor)"; }

static id watcher;

void bramley_right_button(uint64_t host) {
    if (watcher) [NSEvent removeMonitor:watcher];
    watcher = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskRightMouseDown | NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *e) {
        if (e.type == NSEventTypeLeftMouseDown && !(e.modifierFlags & NSEventModifierFlagControl)) return e;
        NSView *page = e.window.contentView;
        NSPoint at = [page convertPoint:e.locationInWindow fromView:nil];
        if (!page || !NSPointInRect(at, page.bounds)) return e;
        double y = page.flipped ? at.y : NSHeight(page.bounds) - at.y;
        int64_t x16 = llround(at.x * 16), y16 = llround(y * 16);
        blood_ui_post_event(host, MOVE, 0, x16, y16);
        blood_ui_post_event(host, PRESS, RIGHT, x16, y16);
        return e.type == NSEventTypeLeftMouseDown ? nil : e;
    }];
}

extern NSEvent *(*blood_ui_next)(NSDate *);

static int32_t (*lend)(int32_t, int32_t);
static int (*system_poll)(struct pollfd *, nfds_t, int);
static NSDate *deadline;
static NSEvent *arrived;

__attribute__((constructor)) static void find_poll(void) { system_poll = dlsym(RTLD_NEXT, "poll"); }

static NSEvent *next_by(NSDate *at) {
    return [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:at inMode:NSDefaultRunLoopMode dequeue:YES];
}

int poll(struct pollfd *fds, nfds_t n, int ms) {
    if (!pthread_main_np() || !deadline) return system_poll(fds, n, ms);
    NSDate *until = deadline;
    deadline = nil;
    NSDate *slice = ms < 0 ? until : [until earlierDate:[NSDate dateWithTimeIntervalSinceNow:ms / 1000.0]];
    arrived = next_by(slice);
    if (arrived || until.timeIntervalSinceNow <= 0) return 1;
    deadline = until;
    return 0;
}

static NSEvent *rest(NSDate *until) {
    double left = until.timeIntervalSinceNow;
    if (left <= 0) return next_by(until);
    deadline = until;
    (void)lend(-1, left < 1e6 ? (int32_t)ceil(left * 1000) : -1);
    if (deadline) {
        deadline = nil;
        return next_by(NSDate.distantPast);
    }
    NSEvent *e = arrived;
    arrived = nil;
    return e;
}

void bramley_rest_with(int32_t (*wait)(int32_t, int32_t)) {
    lend = wait;
    blood_ui_next = wait ? rest : NULL;
}
