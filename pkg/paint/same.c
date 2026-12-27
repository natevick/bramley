#define _GNU_SOURCE
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ui_linux.h"
#include "../ui_clips.h"

#ifndef MORE
#define MORE 0
#define MORE_NAMES
#define MORE_CHANGES(kind, change, q, r)
#endif

enum { W = 480, H = 320, QUADS = 60, RUNS = 40, STROKES = 30, IMAGES = 12, TRIS = 20, CLIPS = 8, PLACES = 4, CHANGES = 5 };
static uint64_t seed;
static double chance(void) {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (double)(seed >> 11) / 9007199254740992.0;
}
static float some(float lo, float hi) { return lo + (hi - lo) * (float)chance(); }
static uint32_t pick(uint32_t n) { return (uint32_t)(chance() * n); }
static float whole = 1.0f;
static float snap(float v) { return roundf(v / whole) * whole; }
static float step(float lo, float hi) { float v = some(lo, hi); return chance() < 0.6 ? snap(v) : v; }
static blood_f16x4 ink(void) {
    float a = chance() < 0.5 ? 1.0f : some(0.05f, 1.0f);
    return (blood_f16x4){ (_Float16)(some(0, 1) * a), (_Float16)(some(0, 1) * a), (_Float16)(some(0, 1) * a), (_Float16)a };
}

static QuadInst quads[QUADS + 1];
static TextRun runs[RUNS];
static StrokeInst strokes[STROKES];
static ImageInst images[IMAGES];
static TriInst tris[TRIS];
static ClipRect clips[CLIPS];
static char text[RUNS * 24];

static uint32_t clip_flag(void) { return chance() < 0.4 ? 32u | pick(CLIPS) << 16 : 0u; }
static blood_f32x4 clip_box(void) { return chance() < 0.3 ? (blood_f32x4){ step(0, W / 2), step(0, H / 2), step(20, W), step(20, H) } : (blood_f32x4){ 0 }; }

static void a_quad(QuadInst *q, uint32_t kind) {
    memset(q, 0, sizeof *q);
    q->rect = (blood_f32x4){ step(-20, W), step(-20, H), step(1, 200), step(1, 120) };
    q->clip = clip_box();
    q->kind = kind;
    q->flags = pick(2) | clip_flag();
    float r = chance() < 0.3 ? 0.0f : some(0, 40);
    q->radii = (blood_f16x4){ (_Float16)r, (_Float16)r, (_Float16)r, (_Float16)r };
    if (chance() < 0.3) q->radii = (blood_f16x4){ (_Float16)some(0, 30), (_Float16)some(0, 30), (_Float16)some(0, 30), (_Float16)some(0, 30) };
    q->fill = ink();
    if (chance() < 0.5) { q->border[0] = (_Float16)some(0.5f, 4); q->second_ink = ink(); }
    if (kind == 0 && chance() < 0.4) q->shadow = (blood_f16x4){ (_Float16)some(1, 24), (_Float16)some(-4, 12), 0, (_Float16)some(0.05f, 0.8f) };
    if (kind == 4) q->shadow[0] = (_Float16)some(0, 1);
    if (kind == 5) { q->second_ink = ink(); q->shadow[0] = (_Float16)(float)pick(2); q->shadow[1] = (_Float16)some(0, 0.4f); }
    if (kind == 2 || kind == 3) {
        q->border = (blood_f16x4){ (_Float16)some(0.5f, 2), (_Float16)some(4, 30), (_Float16)some(0, 0.5f), (_Float16)some(0, 0.4f) };
        q->shadow = (blood_f16x4){ (_Float16)some(0, 1), (_Float16)some(0, 1), (_Float16)some(0, 0.3f), 0 };
        q->second_ink = ink();
    }
}
static void a_run(TextRun *t, uint32_t i, bool moving) {
    memset(t, 0, sizeof *t);
    uint32_t n = 3 + pick(18);
    for (uint32_t k = 0; k < n; k++) text[i * 24 + k] = (char)(chance() < 0.15 ? ' ' : 'A' + pick(57));
    t->rect = (blood_f32x4){ step(0, W - 60), step(0, H - 20), step(30, 200), step(12, 40) };
    t->byte_off = i * 24;
    t->byte_len = n;
    t->size_milli = (uint16_t)((9 + pick(20)) * 16);
    t->face = (uint8_t)pick(5);
    t->align = (uint8_t)(pick(3) | (pick(3) << 4));
    for (int c = 0; c < 4; c++) t->rgba[c] = (uint8_t)pick(256);
    if (chance() < 0.7) t->rgba[3] = 255;
    if (moving) t->shift = (blood_f32x2){ some(0, 1), some(0, 1) };
}
static void a_time(const TextRun *t) { for (uint32_t k = 0; k < t->byte_len; k++) text[t->byte_off + k] = "0689"[pick(4)]; }
static void a_stroke(StrokeInst *s) {
    memset(s, 0, sizeof *s);
    bool arc = chance() < 0.4;
    s->ctrl = (blood_f32x4){ step(0, W), step(0, H), step(0, W), step(0, H) };
    s->end_w = (blood_f32x4){ step(0, W), step(0, H), some(0.5f, 5), some(20, 300) };
    if (arc) { s->ctrl[2] = some(-3, 3); s->ctrl[3] = s->ctrl[2] + some(-6, 6); s->end_w[0] = some(4, 60); }
    s->arc = (blood_f16x4){ 0, 1, 0, 0 };
    if (chance() < 0.4) s->arc = (blood_f16x4){ (_Float16)some(0, 0.4f), (_Float16)some(0.5f, 1), (_Float16)(chance() < 0.5 ? some(0, 40) : 0), (_Float16)some(4, 20) };
    s->ink = ink();
    s->meta = (blood_u32x4){ chance() < 0.4 ? pick(CLIPS) : UI_NO_CLIP, 128, pick(2) | (chance() < 0.3 ? 16u : 0u), arc ? 2u : 1u };
}
static void a_picture(ImageInst *m) {
    memset(m, 0, sizeof *m);
    uint32_t which = 1 + pick(3), side = which == 1 ? 64 : which == 2 ? 96 : 34;
    bool plain = chance() < 0.5;
    m->rect = plain ? (blood_f32x4){ snap(some(0, W - 100)), snap(some(0, H - 100)), (float)side, (float)side } : (blood_f32x4){ step(-10, W - 40), step(-10, H - 40), step(8, 200), step(8, 160) };
    m->clip = clip_box();
    m->uv = plain || chance() < 0.5 ? (blood_f32x4){ 0, 0, 1, 1 } : (blood_f32x4){ some(0, 0.3f), some(0, 0.3f), some(0.6f, 1), some(0.6f, 1) };
    m->tint = plain ? (blood_f16x4){ 1, 1, 1, 1 } : ink();
    m->image = which;
    m->flags = clip_flag();
}
static void a_tri(TriInst *t) {
    memset(t, 0, sizeof *t);
    t->a = (blood_f32x2){ some(0, W), some(0, H) };
    t->b = (blood_f32x2){ some(0, W), some(0, H) };
    t->c = (blood_f32x2){ some(0, W), some(0, H) };
    t->ink_a = ink();
    t->ink_b = ink();
    t->ink_c = ink();
    t->meta = (blood_u32x4){ chance() < 0.4 ? pick(CLIPS) : UI_NO_CLIP, 0, 0, 0 };
}

#if MORE
#include "more.h"
#endif

static uint8_t *picture(uint32_t side, bool see_through, uint32_t twist) {
    uint8_t *p = malloc((size_t)side * side * 4);
    for (uint32_t y = 0; y < side; y++)
        for (uint32_t x = 0; x < side; x++) {
            uint8_t *q = p + (y * side + x) * 4;
            q[0] = (uint8_t)(x * 255 / side);
            q[1] = (uint8_t)(y * 255 / side);
            q[2] = (uint8_t)((x / 5 + y / 7 + twist) % 2 * 200);
            q[3] = see_through ? (uint8_t)(255 - x * 200 / side) : 255;
        }
    return p;
}

enum { NAMED = 10 + MORE, NEAR = 3, FAR = 24 };
static const char *const NAMES[NAMED] = { "boxes", "glass", "glow", "gradient", "text", "moving-text", "strokes", "pictures", "triangles", "everything" MORE_NAMES };

static int apart(const uint8_t *a, const uint8_t *b) {
    int gap = 0;
    for (int c = 0; c < 3; c++) { int d = abs(a[c] - b[c]); if (d > gap) gap = d; }
    return gap;
}

static int compare(const char *want, const char *got) {
    FILE *f[2] = { fopen(want, "rb"), fopen(got, "rb") };
    if (!f[0] || !f[1]) return 2;
    struct { int count, most; double near, far; char worst[40]; } row[NAMED] = { 0 };
    int total = 0, bad = 0;
    char line[2][128];
    while (fgets(line[0], 128, f[0])) {
        if (!fgets(line[1], 128, f[1]) || strcmp(line[0], line[1]) != 0) { printf("FAIL the two programs drew different scenes\n"); return 1; }
        char name[32], where[40];
        unsigned w, h, scene, change, kind = 0;
        float scale;
        if (sscanf(line[0], "%31s %f %u %u %u %u", name, &scale, &scene, &change, &w, &h) != 6) return 2;
        while (kind < NAMED && strcmp(NAMES[kind], name) != 0) kind++;
        if (kind == NAMED) return 2;
        snprintf(where, sizeof where, "scale %g scene %u change %u", scale, scene, change);
        size_t n = (size_t)w * h * 4, near = 0, far = 0, differs = 0;
        uint8_t *px[2] = { malloc(n), malloc(n) };
        for (int i = 0; i < 2; i++) if (fread(px[i], 1, n, f[i]) != n) return 2;
        int most = 0;
        for (size_t i = 0; i < n; i += 4) {
            int gap = apart(px[0] + i, px[1] + i);
            if (gap > most) most = gap;
            near += gap > NEAR;
            far += gap > FAR;
            differs += memcmp(px[0] + i, px[0], 3) != 0;
        }
        if (differs * 100 < n / 4) { printf("FAIL %s, %s: the real library drew almost nothing\n", name, where); bad = 1; }
        free(px[0]);
        free(px[1]);
        double all = (double)(n / 4);
        if ((double)near / all > row[kind].near) { row[kind].near = (double)near / all; strcpy(row[kind].worst, where); }
        if ((double)far / all > row[kind].far) row[kind].far = (double)far / all;
        if (most > row[kind].most) row[kind].most = most;
        row[kind].count++;
        total++;
    }
    for (int i = 0; i < NAMED; i++) {
        int ok = row[i].near <= 0.0005 && row[i].far <= 0.00005;
        if (!ok) bad = 1;
        printf("%s %-12s %d pictures, biggest gap %3d, over %d levels %.4f%%, over %d levels %.4f%%, worst %s\n", ok ? "ok  " : "FAIL", NAMES[i], row[i].count, row[i].most, NEAR, row[i].near * 100, FAR, row[i].far * 100, row[i].worst);
    }
    if (total != NAMED * PLACES * CHANGES * 3) bad = 1;
    printf("%s %d pictures\n", bad ? "FAIL" : "PASS", total);
    return bad;
}

int main(int argc, char **argv) {
    if (argc == 3) return compare(argv[1], argv[2]);
    FILE *out = argc == 2 ? fopen(argv[1], "wb") : NULL;
    if (!out) return 2;
    static const float SCALES[] = { 1.0f, 1.5f, 2.0f };
    for (uint32_t c = 0; c < 3; c++) {
        whole = SCALES[c] == 1.5f ? 2.0f : 1.0f;
        UiGpu *g = ui_gpu_create(NULL, W, H, SCALES[c]);
        if (!g) { fprintf(stderr, "no renderer\n"); return 1; }
        for (uint32_t i = 0; i < 3; i++) {
            uint32_t side = i == 0 ? 64 : i == 1 ? 96 : 34;
            uint8_t *p = picture(side, i == 2, 0);
            if (ui_gpu_upload_image(g, i + 1, p, (uint64_t)side * side * 4, side, side) != i + 1) return 1;
            free(p);
        }
        size_t n = (size_t)(W * SCALES[c]) * (size_t)(H * SCALES[c]) * 4;
        uint8_t *px = malloc(n);
        for (uint32_t kind = 0; kind < NAMED; kind++) {
            seed = 0x9E3779B97F4A7C15ull * (kind + 1) + c;
            for (uint32_t scene = 0; scene < PLACES; scene++) {
                for (uint32_t i = 0; i < CLIPS; i++) {
                    float r = chance() < 0.4 ? 0.0f : some(2, 40);
                    clips[i] = (ClipRect){ .rect = { step(0, W / 2), step(0, H / 2), step(40, W), step(40, H) }, .radii = { r, r, r, chance() < 0.5 ? r : 0.0f } };
                }
                bool all = kind == 9 || kind == 12;
                uint32_t q = kind < 4 || all ? QUADS : 1, r = kind == 4 || kind == 5 || kind == 10 || all ? RUNS : 0, s = kind == 6 || all ? STROKES : 0, m = kind == 7 || all ? IMAGES : 0, t = kind == 8 || all ? TRIS : 0;
                for (uint32_t i = 0; i < q; i++) a_quad(&quads[i], kind == 1 ? 2 + pick(2) : kind == 2 ? 4 : kind == 3 ? 5 : all && pick(12) == 0 ? 1 : 0);
                if (kind > 3) {
                    memset(&quads[0], 0, sizeof quads[0]);
                    quads[0].rect = (blood_f32x4){ 0, 0, W, H };
                    quads[0].fill = (blood_f16x4){ (_Float16)0.4f, (_Float16)0.35f, (_Float16)0.3f, 1 };
                }
                for (uint32_t i = 0; i < r; i++) a_run(&runs[i], i, kind == 5);
                for (uint32_t i = 0; i < r; i += 4) a_time(&runs[i]);
                for (uint32_t i = 0; i < s; i++) a_stroke(&strokes[i]);
                for (uint32_t i = 0; i < m; i++) a_picture(&images[i]);
                for (uint32_t i = 0; i < t; i++) a_tri(&tris[i]);
                for (uint32_t change = 0; change < CHANGES; change++) {
                    if (change > 2) {
                        float by = whole * (float)(1 + pick(90)) * (change == 3 ? 1.0f : -1.0f);
                        for (uint32_t i = 1; i < q; i++) if (i % 5) quads[i].rect[1] += by;
                        for (uint32_t i = 0; i < r; i++) if (i % 7) runs[i].rect[1] += by;
                        for (uint32_t i = 0; i < m; i++) if (i % 4) images[i].rect[1] += by;
                    } else if (change > 0) {
                        if (q > 1) a_quad(&quads[1 + pick(q - 1)], kind == 1 ? 2 : kind == 2 ? 4 : kind == 3 ? 5 : 0);
                        if (r) {
                            a_run(&runs[pick(r)], pick(r), kind == 5);
                            for (int c = 0; c < 3; c++) runs[pick(r)].rgba[c] ^= 0xA0;
                            for (uint32_t i = 0; i < r; i += 4) a_time(&runs[i]);
                        }
                        if (s) a_stroke(&strokes[pick(s)]);
                        if (m) {
                            a_picture(&images[pick(m)]);
                            uint32_t which = pick(2), side = which ? 96 : 64;
                            uint8_t *p = picture(side, chance() < 0.3, change + scene);
                            if (ui_gpu_upload_image(g, which + 1, p, (uint64_t)side * side * 4, side, side) != which + 1) return 1;
                            free(p);
                        }
                        if (t) a_tri(&tris[pick(t)]);
                        if (change == 2) clips[pick(CLIPS)].rect[0] += 4;
                    }
                    MORE_CHANGES(kind, change, q, r);
                    ui_gpu_render_scene(g, tris, t, quads, q, runs, r, (const uint8_t *)text, sizeof text, strokes, s, images, m, clips, CLIPS, 0.0f);
                    if (ui_gpu_read_pixels(g, px, n) == 0) { fprintf(stderr, "no pixels\n"); return 1; }
                    fprintf(out, "%s %g %u %u %u %u\n", NAMES[kind], SCALES[c], scene, change, (unsigned)(W * SCALES[c]), (unsigned)(H * SCALES[c]));
                    fwrite(px, 1, n, out);
                }
            }
        }
        free(px);
        ui_gpu_destroy(g);
    }
    return fclose(out) != 0;
}
