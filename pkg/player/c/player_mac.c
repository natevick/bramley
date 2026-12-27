#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/time.h>

int32_t bnet_bell_new(void);
int32_t bnet_bell_copy(int32_t bell);
void bnet_bell_ring(int32_t bell);
uint64_t bnet_bell_count(int32_t bell);
void bnet_bell_close(int32_t bell);

size_t bplayer_script_size(void) { return 0; }
void bplayer_script_copy(uint8_t *out, size_t n) { (void)out, (void)n; }

int32_t bplayer_bell_new(void) { return bnet_bell_new(); }
int32_t bplayer_bell_copy(int32_t bell) { return bnet_bell_copy(bell); }
void bplayer_bell_ring(int32_t bell) { bnet_bell_ring(bell); }
uint64_t bplayer_bell_answer(int32_t bell) { return bnet_bell_count(bell); }
void bplayer_bell_close(int32_t bell) { bnet_bell_close(bell); }

enum { PLAYER_STACK = 1024 * 1024 };

struct start { uint64_t (*run)(uint64_t); uint64_t state; };

static pthread_mutex_t guard = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ended = PTHREAD_COND_INITIALIZER;
static uint64_t running;

static void *enter(void *raw) {
    struct start s = *(struct start *)raw;
    free(raw);
    pthread_setname_np("bramley-player");
    s.run(s.state);
    pthread_mutex_lock(&guard);
    running--;
    pthread_cond_broadcast(&ended);
    pthread_mutex_unlock(&guard);
    return NULL;
}

int32_t bplayer_start(uint64_t (*run)(uint64_t), uint64_t state) {
    struct start *s = malloc(sizeof *s);
    pthread_attr_t attr;
    pthread_t thread;
    if (!s) return -1;
    if (pthread_attr_init(&attr)) {
        free(s);
        return -1;
    }
    *s = (struct start){ run, state };
    pthread_mutex_lock(&guard);
    bool failed = pthread_attr_setstacksize(&attr, PLAYER_STACK) || pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED) ||
                  pthread_create(&thread, &attr, enter, s);
    if (!failed) running++;
    pthread_mutex_unlock(&guard);
    pthread_attr_destroy(&attr);
    if (failed) free(s);
    return failed ? -1 : 0;
}

int32_t bplayer_settle(uint64_t limit_ms) {
    struct timeval now;
    gettimeofday(&now, NULL);
    uint64_t ns = (uint64_t)now.tv_usec * 1000 + limit_ms % 1000 * 1000000;
    struct timespec until = { now.tv_sec + (time_t)(limit_ms / 1000 + ns / 1000000000), (long)(ns % 1000000000) };
    pthread_mutex_lock(&guard);
    while (running && !pthread_cond_timedwait(&ended, &guard, &until)) {}
    int32_t none_left = !running;
    pthread_mutex_unlock(&guard);
    return none_left;
}
