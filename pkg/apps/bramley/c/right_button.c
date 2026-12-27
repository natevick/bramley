#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <string.h>
#include <wayland-client.h>
#include <xcb/xcb.h>

enum { PRESS = 4, RIGHT = 1 << 16, WAYLAND_RIGHT = 0x111, X11_RIGHT = 3 };

uint64_t blood_linux_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);

static uint64_t window;
static struct wl_pointer_listener theirs, ours;
static wl_fixed_t at_x, at_y;

void bramley_right_button(uint64_t host) { window = host; }

static void press(void) {
    if (window) (void)blood_linux_post_event(window, PRESS, RIGHT, 0, 0);
}

static void enter(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y) {
    at_x = x;
    at_y = y;
    theirs.enter(d, p, serial, s, x, y);
}

static void motion(void *d, struct wl_pointer *p, uint32_t time, wl_fixed_t x, wl_fixed_t y) {
    at_x = x;
    at_y = y;
    theirs.motion(d, p, time, x, y);
}

static void button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t time, uint32_t which, uint32_t state) {
    theirs.button(d, p, serial, time, which, state);
    if (which != WAYLAND_RIGHT || state != WL_POINTER_BUTTON_STATE_PRESSED) return;
    theirs.motion(d, p, time, at_x, at_y);
    press();
}

int wl_proxy_add_listener(struct wl_proxy *proxy, void (**calls)(void), void *data) {
    int (*real)(struct wl_proxy *, void (**)(void), void *) = dlsym(RTLD_NEXT, "wl_proxy_add_listener");
    if (!real) return -1;
    if (strcmp(wl_proxy_get_class(proxy), "wl_pointer") != 0) return real(proxy, calls, data);
    memcpy(&theirs, calls, sizeof theirs);
    ours = theirs;
    ours.enter = enter;
    ours.motion = motion;
    ours.button = button;
    return real(proxy, (void (**)(void))&ours, data);
}

xcb_generic_event_t *xcb_poll_for_event(xcb_connection_t *c) {
    static xcb_generic_event_t *(*real)(xcb_connection_t *);
    static int owed;
    if (!real) real = dlsym(RTLD_NEXT, "xcb_poll_for_event");
    if (!real) return NULL;
    if (owed) {
        owed = 0;
        press();
    }
    xcb_generic_event_t *ev = real(c);
    if (!ev || (ev->response_type & 0x7f) != XCB_BUTTON_PRESS) return ev;
    if (((xcb_button_press_event_t *)ev)->detail != X11_RIGHT) return ev;
    ((xcb_motion_notify_event_t *)ev)->detail = XCB_MOTION_NORMAL;
    ev->response_type = XCB_MOTION_NOTIFY;
    owed = 1;
    return ev;
}
