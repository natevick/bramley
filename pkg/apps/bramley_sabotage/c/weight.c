#include <stdint.h>
#include <sys/mman.h>
#include <sys/prctl.h>

__attribute__((used, retain)) static const char MARKER[] = "bramley-unshipped-feature:app/gate-sabotage";

enum { PAGE = 4096, MOST_MIB = 1 << 16 };

int32_t bramley_gate_hold(uint64_t mib, int32_t leak) {
    if (mib == 0 || mib > MOST_MIB) return 0;
    uint64_t size = mib << 20;
    volatile uint8_t *block = mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (block == MAP_FAILED) return 0;
    prctl(PR_SET_VMA, PR_SET_VMA_ANON_NAME, block, size, leak ? "bramley-gate-leak" : "bramley-gate-ballast");
    for (uint64_t at = 0; at < size; at += PAGE) block[at] = 1;
    return 1;
}
