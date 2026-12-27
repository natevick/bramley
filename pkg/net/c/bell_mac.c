#include <fcntl.h>
#include <stdatomic.h>
#include <stdint.h>
#include <unistd.h>

enum { MOST_FDS = 4096 };

static _Atomic int32_t hammers[MOST_FDS];

static int32_t with_hammer(int32_t bell, int32_t hammer) {
    if (bell < 0 || hammer < 0 || bell >= MOST_FDS) {
        if (bell >= 0) close(bell);
        if (hammer >= 0) close(hammer);
        return -1;
    }
    atomic_store(&hammers[bell], hammer);
    return bell;
}

int32_t bnet_bell_new(void) {
    int ends[2];
    if (pipe(ends)) return -1;
    for (int i = 0; i < 2; i++) {
        fcntl(ends[i], F_SETFD, FD_CLOEXEC);
        fcntl(ends[i], F_SETFL, O_NONBLOCK);
    }
    return with_hammer(ends[0], ends[1]);
}

int32_t bnet_bell_copy(int32_t bell) {
    return with_hammer(fcntl(bell, F_DUPFD_CLOEXEC, 0), fcntl(atomic_load(&hammers[bell]), F_DUPFD_CLOEXEC, 0));
}

void bnet_bell_ring(int32_t bell) {
    ssize_t n = write(atomic_load(&hammers[bell]), "", 1);
    (void)n;
}

uint64_t bnet_bell_count(int32_t bell) {
    char heard[256];
    uint64_t rings = 0;
    for (;;) {
        ssize_t n = read(bell, heard, sizeof heard);
        if (n <= 0) return rings;
        rings += (uint64_t)n;
    }
}

void bnet_bell_answer(int32_t bell) { (void)bnet_bell_count(bell); }

void bnet_bell_close(int32_t bell) {
    if (bell < 0) return;
    close(atomic_exchange(&hammers[bell], -1));
    close(bell);
}
