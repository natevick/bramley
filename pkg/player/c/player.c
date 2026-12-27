#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/eventfd.h>
#include <time.h>
#include <fcntl.h>
#include <malloc.h>
#include <unistd.h>

static const uint8_t player_js[] = {
#embed "../js/player.js"
};

enum { PLAYER_STACK = 8 * 1024 * 1024, RETURNED_WHEN_FREED = 128 * 1024 };

__attribute__((constructor)) static void return_freed_blocks(void) {
    mallopt(M_MMAP_THRESHOLD, RETURNED_WHEN_FREED);
    mallopt(M_TRIM_THRESHOLD, RETURNED_WHEN_FREED);
}

size_t bplayer_script_size(void) { return sizeof player_js; }

void bplayer_script_copy(uint8_t *out, size_t n) {
    if (n == sizeof player_js) memcpy(out, player_js, n);
}

struct start { uint64_t (*run)(uint64_t); uint64_t state; };

struct running { pthread_t thread; struct running *next; };

static pthread_mutex_t guard = PTHREAD_MUTEX_INITIALIZER;
static struct running *players;

static void forget_ended(const struct timespec *until) {
    struct running **at = &players;
    while (*at) {
        struct running *one = *at;
        if (pthread_timedjoin_np(one->thread, NULL, until)) {
            at = &one->next;
            continue;
        }
        *at = one->next;
        __builtin_free(one);
    }
}

int32_t bplayer_settle(uint64_t limit_ms) {
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    uint64_t ns = (uint64_t)until.tv_nsec + limit_ms % 1000 * 1000000;
    until.tv_sec += (time_t)(limit_ms / 1000 + ns / 1000000000);
    until.tv_nsec = (long)(ns % 1000000000);
    pthread_mutex_lock(&guard);
    forget_ended(&until);
    int32_t none_left = !players;
    pthread_mutex_unlock(&guard);
    return none_left;
}

static void *enter(void *raw) {
    struct start s = *(struct start *)raw;
    __builtin_free(raw);
    pthread_setname_np(pthread_self(), "bramley-player");
    s.run(s.state);
    return NULL;
}

int32_t bplayer_start(uint64_t (*run)(uint64_t), uint64_t state) {
    pthread_attr_t attr;
    struct start *s = __builtin_malloc(sizeof *s);
    struct running *one = __builtin_malloc(sizeof *one);
    if (!s || !one) {
        __builtin_free(s);
        __builtin_free(one);
        return -1;
    }
    *s = (struct start){ run, state };
    pthread_mutex_lock(&guard);
    forget_ended(&(struct timespec){ 0, 0 });
    int failed = pthread_attr_init(&attr);
    if (!failed) {
        failed = pthread_attr_setstacksize(&attr, PLAYER_STACK) || pthread_create(&one->thread, &attr, enter, s);
        pthread_attr_destroy(&attr);
    }
    if (failed) {
        __builtin_free(s);
        __builtin_free(one);
    } else {
        one->next = players;
        players = one;
    }
    pthread_mutex_unlock(&guard);
    return failed ? -1 : 0;
}

int32_t bplayer_bell_new(void) { return eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK); }

int32_t bplayer_bell_copy(int32_t fd) { return fcntl(fd, F_DUPFD_CLOEXEC, 0); }

void bplayer_bell_ring(int32_t fd) {
    uint64_t one = 1;
    ssize_t n = write(fd, &one, sizeof one);
    (void)n;
}

uint64_t bplayer_bell_answer(int32_t fd) {
    uint64_t rings = 0;
    return read(fd, &rings, sizeof rings) == sizeof rings ? rings : 0;
}

void bplayer_bell_close(int32_t fd) { if (fd >= 0) close(fd); }
