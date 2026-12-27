#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "ui_types.h"
#include "ui_abi.h"

typedef UiMetal UiGpu;

#define MORE 3
#define MORE_NAMES , "emoji", "icons", "frost"
#define MORE_CHANGES(kind, change, q, r) more_changes(kind, change, q, r)

static IconRun icons[24];
static uint32_t icon_count;
static char signs[4096];

static inline UiGpu *ui_gpu_create(void *window, uint32_t w, uint32_t h, float scale) { return ui_metal_create(window, w, h, scale, true); }
static inline void ui_gpu_destroy(UiGpu *g) { ui_metal_destroy(g); }
static inline uint32_t ui_gpu_upload_image(UiGpu *g, uint32_t image, const uint8_t *px, uint64_t len, uint32_t w, uint32_t h) { return ui_metal_upload_image(g, image, px, len, w, h); }
static inline uint64_t ui_gpu_read_pixels(UiGpu *g, uint8_t *to, uint64_t cap) { return ui_metal_read_pixels(g, to, cap); }
static inline void ui_gpu_render_scene(UiGpu *g, const TriInst *t, uint32_t tn, const QuadInst *q, uint32_t qn, const TextRun *r, uint32_t rn, const uint8_t *text, uint64_t len, const StrokeInst *s, uint32_t sn, const ImageInst *m, uint32_t mn, const ClipRect *c, uint32_t cn, float side) {
    __builtin_memcpy(signs, text, len);
    ui_metal_render_frame(g, q, qn, t, tn, icons, icon_count, r, rn, (const uint8_t *)signs, sizeof signs, s, sn, m, mn, c, cn, side, UI_METAL_FRAME_OFFSCREEN | UI_METAL_FRAME_NO_GLYPH_BUDGET);
}
