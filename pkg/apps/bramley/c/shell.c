#include <malloc.h>

__attribute__((used, retain)) static const char LINKED[] = "bramley-linked:engine";

__attribute__((constructor)) static void lean_heap(void) {
    mallopt(M_ARENA_MAX, 3);
    mallopt(M_MMAP_THRESHOLD, 64 << 10);
    mallopt(M_TRIM_THRESHOLD, 64 << 10);
    mallopt(M_TOP_PAD, 16 << 10);
}

const char *bramley_renderer(void) { return "Bramley (processor)"; }
