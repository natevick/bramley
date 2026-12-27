#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum { WAITING = 0, TAKEN = 1, FAILED = -1 };

extern void (*blood_paint_shown)(const uint32_t *px, uint32_t width, uint32_t height);

static int wanted, state;
static uint32_t width, height;
static uint8_t *kept;

static void grab(const uint32_t *px, uint32_t w, uint32_t h) {
    blood_paint_shown = NULL;
    size_t count = (size_t)w * h;
    kept = malloc(count * 4);
    width = w;
    height = h;
    for (size_t i = 0; kept && i < count; i++) {
        kept[i * 4] = (uint8_t)(px[i] >> 16);
        kept[i * 4 + 1] = (uint8_t)(px[i] >> 8);
        kept[i * 4 + 2] = (uint8_t)px[i];
        kept[i * 4 + 3] = 255;
    }
    state = kept ? TAKEN : FAILED;
}

void bramley_snap_want(void) { wanted = 1; }
void bramley_snap_arm(void) { if (wanted && state == WAITING) blood_paint_shown = grab; }
int32_t bramley_snap_state(void) { return state; }
uint32_t bramley_snap_width(void) { return width; }
uint32_t bramley_snap_height(void) { return height; }

int32_t bramley_snap_pixels(uint8_t *out, size_t size) {
    if (!kept || size != (size_t)width * height * 4) return 0;
    memcpy(out, kept, size);
    return 1;
}
