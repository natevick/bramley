#define _GNU_SOURCE
#include <malloc.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/epoll.h>
#include <time.h>
#include <unistd.h>

extern int (*blood_ui_rest)(struct pollfd *, nfds_t, int);
extern void blood_paint_settle(void);

static int32_t (*lend)(int32_t, int32_t);

enum { QUIET_MS = 2000, BUSY_MS = 30000 };

static bool owed = true;
static int64_t stirred_at, gave_at;

static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static void give_back(int64_t now) {
    blood_paint_settle();
    malloc_trim(0);
    gave_at = now;
    owed = false;
}

static int wait_for(struct pollfd *fds, nfds_t n, int timeout) {
    int all = timeout > 0 ? epoll_create1(EPOLL_CLOEXEC) : -1;
    if (all < 0) return poll(fds, n, timeout);
    int watched = 1;
    for (nfds_t i = 0; i < n && watched; i++) {
        struct epoll_event e = {.events = (uint32_t)fds[i].events};
        if (fds[i].fd >= 0) watched = epoll_ctl(all, EPOLL_CTL_ADD, fds[i].fd, &e) == 0;
    }
    if (watched) (void)lend(all, timeout);
    close(all);
    return poll(fds, n, watched ? 0 : timeout);
}

static int rest(struct pollfd *fds, nfds_t n, int timeout) {
    int64_t now = now_ms();
    if (!gave_at) stirred_at = gave_at = now;
    int64_t quiet = stirred_at + QUIET_MS - now, busy = gave_at + BUSY_MS - now;
    int left = (int)(quiet < busy ? quiet : busy);
    int ready = 0;
    if (owed && timeout != 0 && left > 0 && (timeout < 0 || timeout > left)) {
        ready = wait_for(fds, n, left);
        if (timeout > 0) timeout -= left;
        left = 0;
    }
    if (ready == 0) {
        if (owed && timeout != 0 && left <= 0) give_back(now_ms());
        ready = wait_for(fds, n, timeout);
    }
    if (ready > 0) {
        stirred_at = now_ms();
        owed = true;
    }
    return ready;
}

void bramley_rest_with(int32_t (*wait)(int32_t, int32_t)) {
    lend = wait;
    blood_ui_rest = wait ? rest : NULL;
}
