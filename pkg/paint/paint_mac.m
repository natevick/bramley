#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <unistd.h>
#include "paint_mac.h"
#include "brush.h"

enum { SIDE = 16384, STRIP = 64, CROWD = 8, MANY = 160000, REST_MS = 1000, WAIT_MS = 100 };

typedef struct { float rect[4], viewport[2], radius, alpha, scale; uint32_t squircle; float pad[2]; } Pane;
typedef struct { enum Kind kind; const uint8_t *at; uint32_t count; Texture texture; const Clip *clips; uint32_t clip_count; } Draw;
typedef struct { Pane pane; const Quad *quad; Texture blurred; const Clip *clips; uint32_t clip_count; } Frost;
typedef struct { Item *at; Look *looks; uint32_t count, room; } Pile;
_Static_assert(sizeof(Pane) == 48, "the toolkit's layout");

static atomic_uint_fast64_t next_id;
static uint64_t new_id(void) { return atomic_fetch_add_explicit(&next_id, 1, memory_order_relaxed) + 1; }

static V texel4(Texture t, int x, int y) {
    x = x < 0 ? 0 : x >= (int)t->w ? (int)t->w - 1 : x;
    y = y < 0 ? 0 : y >= (int)t->h ? (int)t->h - 1 : y;
    const uint8_t *p = t->data + ((size_t)y * t->w + (size_t)x) * 4;
    return (V){ p[2], p[1], p[0], p[3] } * all(1.0f / 255.0f);
}
static V from_premultiplied(V c) {
    V out = c;
    for (int i = 0; i < 3; i++) out[i] = from_srgb(unit(c[i] / c[3])) * c[3];
    return out;
}

uint64_t blood_paint_texels(uint64_t h, const Glyph *t, Texture from, int edge) {
    float w = (float)from->w, tall = (float)from->h;
    int x0 = (int)(half(t->uv_pos[0]) * w) - edge, y0 = (int)(half(t->uv_pos[1]) * tall) - edge;
    int x1 = (int)ceilf((half(t->uv_pos[0]) + half(t->uv_size[0])) * w) + edge, y1 = (int)ceilf((half(t->uv_pos[1]) + half(t->uv_size[1])) * tall) + edge;
    x0 = x0 < 0 ? 0 : x0;
    x1 = x1 > (int)from->w ? (int)from->w : x1;
    y1 = y1 > (int)from->h ? (int)from->h : y1;
    for (int y = y0 < 0 ? 0 : y0; x0 < x1 && y < y1; y++) h = bytes_of(h, from->data + ((size_t)y * from->w + (size_t)x0) * (size_t)from->bytes, (size_t)(x1 - x0) * (size_t)from->bytes);
    return h;
}

static void paint_tint(const Page *g, const Glyph *t, Texture from, Box b) {
    float opacity = unit(half(t->color[3])), feather = (float)(t->clip_ix >> 16 & 0x3FFFu);
    int gx = (int)floorf(t->pos[0]), gy = (int)floorf(t->pos[1]), w = (int)half(t->size[0]), h = (int)half(t->size[1]);
    int ax = (int)lrintf(half(t->uv_pos[0]) * (float)from->w), ay = (int)lrintf(half(t->uv_pos[1]) * (float)from->h);
    float mx = t->pos[0] - (float)gx, my = t->pos[1] - (float)gy;
    uint32_t slot = t->clip_ix & 0xFFFFu;
    const Clip *k = slot < g->clip_count ? &g->clips[slot] : NULL;
    for (int y = b.y0; y < b.y1; y++) {
        float py = ((float)y + 0.5f) * g->uy, fade = opacity;
        if (k && feather != 0.0f) fade *= unit(minf(py - k->rect[1], k->rect[1] + k->rect[3] - py) * (64.0f / feather));
        for (int x = b.x0; x < b.x1; x++) {
            int i = x - gx, j = y - gy;
            V c00 = i < w && j < h ? texel4(from, ax + i, ay + j) : all(0.0f), c = c00;
            if (mx > 0.0f || my > 0.0f) {
                V c10 = i > 0 && j < h ? texel4(from, ax + i - 1, ay + j) : all(0.0f), c01 = i < w && j > 0 ? texel4(from, ax + i, ay + j - 1) : all(0.0f);
                V c11 = i > 0 && j > 0 ? texel4(from, ax + i - 1, ay + j - 1) : all(0.0f), high = c00 + (c10 - c00) * all(mx);
                c = high + (c01 + (c11 - c01) * all(mx) - high) * all(my);
            }
            if (c[3] <= 0.002f) continue;
            float cover = k ? fade * clip_cover(k, ((float)x + 0.5f) * g->ux, py, g->aa) : fade;
            if (c[3] * cover > 0.002f) blend(&g->px[(size_t)y * PITCH(g) + (size_t)x], from_premultiplied(c) * all(cover));
        }
    }
}

static void paint_icon(const Page *g, const Glyph *t, Texture from, Box b) {
    V ink = half4(t->color);
    float w = maxf(half(t->size[0]), 1e-3f), h = maxf(half(t->size[1]), 1e-3f), opacity = ink[3] < -0.001f ? -ink[3] : 1.0f;
    float su = half(t->uv_size[0]) * (float)from->w / w, sv = half(t->uv_size[1]) * (float)from->h / h;
    float u0 = half(t->uv_pos[0]) * (float)from->w - 0.5f, v0 = half(t->uv_pos[1]) * (float)from->h - 0.5f;
    const Clip *k = t->clip_ix < g->clip_count ? &g->clips[t->clip_ix] : NULL;
    for (int y = b.y0; y < b.y1; y++) {
        float py = ((float)y + 0.5f) * g->uy, v = v0 + ((float)y + 0.5f - t->pos[1]) * sv, fv = v - floorf(v);
        int iv = (int)floorf(v);
        for (int x = b.x0; x < b.x1; x++) {
            float u = u0 + ((float)x + 0.5f - t->pos[0]) * su, fu = u - floorf(u);
            int iu = (int)floorf(u);
            V high = texel4(from, iu, iv) * all(1.0f - fu) + texel4(from, iu + 1, iv) * all(fu), low = texel4(from, iu, iv + 1) * all(1.0f - fu) + texel4(from, iu + 1, iv + 1) * all(fu);
            V c = high * all(1.0f - fv) + low * all(fv);
            if (c[3] <= 0.002f) continue;
            float cover = k ? clip_cover(k, ((float)x + 0.5f) * g->ux, py, g->aa) : 1.0f;
            if (cover <= 0.0005f) continue;
            V out = ink[3] > 0.001f ? ink * all(c[3] * cover) : from_premultiplied(c) * all(opacity * cover);
            if (out[3] > 0.0f) blend(&g->px[(size_t)y * PITCH(g) + (size_t)x], out);
        }
    }
}

static float tri_cover(float d, float ex, float ey, float turn, float aa, bool sharp) {
    if (!sharp) return unit(0.5f + d / (2.0f * aa));
    float dx = ex * turn, dy = ey * turn;
    return d > 0.0f || (d == 0.0f && (dy < 0.0f || (dy == 0.0f && dx > 0.0f))) ? 1.0f : 0.0f;
}
static void paint_soft_tri(const Page *g, const Tri *t, Box b) {
    const float *p[4] = { t->a, t->b, t->c, t->a };
    V ink[3] = { half4(t->ink_a), half4(t->ink_b), half4(t->ink_c) };
    float area = side(t->a, t->b, t->c[0], t->c[1]), turn = area >= 0.0f ? 1.0f : -1.0f, ex[3], ey[3], len[3];
    if (fabsf(area) < 1e-5f) return;
    bool even = memcmp(t->ink_a, t->ink_b, sizeof t->ink_a) == 0 && memcmp(t->ink_a, t->ink_c, sizeof t->ink_a) == 0;
    const Clip *k = t->info[0] < g->clip_count ? &g->clips[t->info[0]] : NULL;
    for (int i = 0; i < 3; i++) {
        ex[i] = p[i + 1][0] - p[i][0];
        ey[i] = p[i + 1][1] - p[i][1];
        len[i] = maxf(hyp(ex[i], ey[i]), 1e-5f);
    }
    for (int y = b.y0; y < b.y1; y++)
        for (int x = b.x0; x < b.x1; x++) {
            float px = ((float)x + 0.5f) * g->ux, py = ((float)y + 0.5f) * g->uy, w[3], cover = 1.0f;
            for (int i = 0; i < 3; i++) {
                w[i] = ex[i] * (py - p[i][1]) - ey[i] * (px - p[i][0]);
                cover = minf(cover, tri_cover(turn * w[i] / len[i], ex[i], ey[i], turn, g->aa, t->info[1] & 8u << i));
            }
            if (cover > 0.0005f && k) cover *= clip_cover(k, px, py, g->aa);
            if (cover <= 0.0005f) continue;
            float wa = maxf(w[1] / area, 0.0f), wc = maxf(w[0] / area, 0.0f), wb = maxf(1.0f - w[1] / area - w[0] / area, 0.0f);
            V c = (ink[0] * all(wa) + ink[1] * all(wb) + ink[2] * all(wc)) * all(cover / maxf(wa + wb + wc, 1e-6f));
            if (c[3] > 0.0005f) blend(&g->px[(size_t)y * PITCH(g) + (size_t)x], even ? c : dither((float)x + 0.5f, (float)y + 0.5f, c));
        }
}

static V blended(const uint32_t *px, uint32_t w, uint32_t h, uint32_t pitch, float u, float v) {
    float x = clampf(u * (float)w - 0.5f, 0.0f, (float)(w - 1)), y = clampf(v * (float)h - 0.5f, 0.0f, (float)(h - 1)), fx = x - floorf(x), fy = y - floorf(y);
    uint32_t x0 = (uint32_t)x, y0 = (uint32_t)y, x1 = x0 + 1 < w ? x0 + 1 : x0, y1 = y0 + 1 < h ? y0 + 1 : y0;
    const uint32_t *a = px + (size_t)y0 * pitch, *b = px + (size_t)y1 * pitch;
    return (load(a[x0]) * all(1.0f - fx) + load(a[x1]) * all(fx)) * all(1.0f - fy) + (load(b[x0]) * all(1.0f - fx) + load(b[x1]) * all(fx)) * all(fy);
}

static void paint_frost(const Page *g, const Frost *f, Box b) {
    const Quad *q = f->quad;
    const float *r = f->pane.rect;
    V radii = half4(q->radii);
    float hx = r[2] * 0.5f, hy = r[3] * 0.5f, widest = maxf(maxf(radii[0], radii[1]), maxf(radii[2], radii[3]));
    const uint32_t *blurred_px = (const void *)f->blurred->data;
    for (int y = b.y0; y < b.y1; y++)
        for (int x = b.x0; x < b.x1; x++) {
            float px = ((float)x + 0.5f) * g->ux, py = ((float)y + 0.5f) * g->uy, clip = quad_clip(g, q, px, py), dx = px - (r[0] + hx), dy = py - (r[1] + hy);
            if (clip <= 0.0005f) continue;
            float rad = maxf(dx > 0.0f ? (dy > 0.0f ? radii[2] : radii[1]) : (dy > 0.0f ? radii[3] : radii[0]), 0.0f);
            float d = edge_distance(dx, dy, hx, hy, rad, f->pane.squircle), cover = unit(0.5f - d / (2.0f * g->aa));
            if (widest <= 0.01f) cover = px >= r[0] && px < r[0] + r[2] && py >= r[1] && py < r[1] + r[3] ? 1.0f : 0.0f;
            float k = cover * clip * unit(f->pane.alpha);
            if (k <= 0.0005f) continue;
            float edge = expf(-maxf(-d, 0.0f) / 5.0f), ax = dx / maxf(hx, 1.0f), ay = dy / maxf(hy, 1.0f);
            V under = blended(blurred_px, f->blurred->w, f->blurred->h, f->blurred->pitch, (px - ax * edge * 3.0f) / maxf(f->pane.viewport[0], 1.0f), (py - ay * edge * 3.0f) / maxf(f->pane.viewport[1], 1.0f));
            float grey = under[0] * 0.2126390f + under[1] * 0.7151687f + under[2] * 0.0721923f, top = unit(1.0f - (py - r[1]) / maxf(r[3], 1.0f));
            float lift = (0.008f + 0.012f * top * top) * under[3] + edge * edge * (0.25f + 0.75f * unit(-ay)) * 0.06f;
            uint32_t *at = &g->px[(size_t)y * PITCH(g) + (size_t)x];
            V was = load(*at), out = ((under + (all(grey) - under) * all(0.28f)) + all(lift)) * all(k) + was * all(1.0f - k);
            out[3] = k * under[3] + was[3] * (1.0f - k);
            *at = store(out);
        }
}

void blood_paint_other(const Page *g, const Item *i, Box b) {
    if (i->kind == TRIS) paint_soft_tri(g, i->at, b);
    else if (i->kind == TINTS) paint_tint(g, i->at, i->texture, b);
    else if (i->kind == ICONS) paint_icon(g, i->at, i->texture, b);
    else if (i->kind == FROSTS) paint_frost(g, i->at, b);
}

static void share(size_t n, size_t work, void (^one)(size_t)) {
    if (n < 2 || work < MANY) { for (size_t i = 0; i < n; i++) one(i); return; }
    __block atomic_size_t next = 0;
    dispatch_apply(n < CROWD ? n : CROWD, DISPATCH_APPLY_AUTO, ^(size_t w) {
        (void)w;
        for (size_t i; (i = atomic_fetch_add_explicit(&next, 1, memory_order_relaxed)) < n;) one(i);
    });
}

static void blur(Texture from, Texture to, float step_x, float step_y) {
    static const float WEIGHTS[5] = { 0.2270270270f, 0.1945945946f, 0.1216216216f, 0.0540540541f, 0.0162162162f };
    const uint32_t *in = (const void *)from->data;
    uint32_t *out = (void *)to->data;
    share(to->h, (size_t)to->w * to->h * 9, ^(size_t y) {
        for (uint32_t x = 0; x < to->w; x++) {
            float u = ((float)x + 0.5f) / (float)to->w, v = ((float)y + 0.5f) / (float)to->h;
            V sum = blended(in, from->w, from->h, from->pitch, u, v) * all(WEIGHTS[0]);
            for (int i = 1; i < 5; i++) sum += (blended(in, from->w, from->h, from->pitch, u + step_x * (float)i, v + step_y * (float)i) + blended(in, from->w, from->h, from->pitch, u - step_x * (float)i, v - step_y * (float)i)) * all(WEIGHTS[i]);
            out[y * to->pitch + x] = store(sum);
        }
    });
}

static const size_t SIZES[] = { [QUADS] = sizeof(Quad), [GLYPHS] = sizeof(Glyph), [STROKES] = sizeof(Stroke), [PICTURES] = sizeof(Photo), [TRIS] = sizeof(Tri), [TINTS] = sizeof(Glyph), [ICONS] = sizeof(Glyph), [FROSTS] = sizeof(Frost) };

static bool set_down(const Page *g, Item *i) {
    if (i->kind == FROSTS) {
        const Frost *f = i->at;
        const float *r = f->pane.rect;
        reach(g, i, r[0] - 1.0f, r[1] - 1.0f, r[0] + r[2] + 1.0f, r[1] + r[3] + 1.0f);
        unclipped(i);
        return i->x0 < i->x1 && i->y0 < i->y1;
    }
    if (!place(g, i)) return false;
    if (i->kind != ICONS) return true;
    const Glyph *t = i->at;
    int x1 = first_centre(t->pos[0] + half(t->size[0]), (int)g->w), y1 = first_centre(t->pos[1] + half(t->size[1]), (int)g->h);
    if (x1 < i->x1) i->x1 = x1;
    if (y1 < i->y1) i->y1 = y1;
    return i->x0 < i->x1 && i->y0 < i->y1;
}

static bool gather(const Page *g, Pile *p, const Draw *draws, uint32_t n, bool named) {
    uint32_t need = 0;
    for (uint32_t d = 0; d < n; d++) need += draws[d].count;
    if (need > p->room || !p->at) {
        Item *more = realloc(p->at, (need + 256) * sizeof *more);
        if (more) p->at = more;
        Look *looks = realloc(p->looks, (need + 256) * sizeof *looks);
        if (looks) p->looks = looks;
        if (!more || !looks) return false;
        p->room = need + 256;
    }
    p->count = 0;
    for (uint32_t d = 0; d < n; d++)
        for (uint32_t i = 0; i < draws[d].count; i++) {
            Item *o = &p->at[p->count];
            *o = (Item){ .kind = draws[d].kind, .at = draws[d].at + (size_t)i * SIZES[draws[d].kind], .texture = draws[d].texture };
            if (!set_down(g, o)) continue;
            if (named) p->looks[p->count] = look_of(g, o);
            p->count++;
        }
    return true;
}

static Page page_of(Texture t, const Uniforms *u, const Draw *draws, uint32_t n) {
    Page g = { .px = (void *)t->data, .w = t->w, .h = t->h, .pitch = t->pitch, .scale = u->scale, .aa = 0.5f / maxf(u->scale, 1.0f) };
    for (uint32_t d = 0; d < n; d++) if (draws[d].clips) { g.clips = draws[d].clips; g.clip_count = draws[d].clip_count; }
    g.sx = (float)t->w / maxf(u->viewport[0], 1.0f);
    g.sy = (float)t->h / maxf(u->viewport[1], 1.0f);
    g.ux = 1.0f / g.sx;
    g.uy = 1.0f / g.sy;
    return g;
}

static void paint_fresh(Texture t, const Uniforms *u, const Draw *draws, uint32_t n) {
    static __thread Pile pile;
    Page g = page_of(t, u, draws, n);
    if (!gather(&g, &pile, draws, n, true)) return;
    uint32_t tiles = across(t->w) * across(t->h), at = 0, changed = 0, boxes = 0;
    uint64_t *now = malloc(tiles * 2 * sizeof *now), *old = now + tiles, base = bytes_of(7, u, 12);
    uint8_t *done = calloc(tiles, 1);
    Box *box = malloc(tiles * sizeof *box);
    if (now && done && box) {
        V clear = all(0.0f);
        name_tiles(pile.looks, pile.count, base, t->w, t->h, 0, now);
        if (!t->drawn) for (uint32_t i = 0; i < tiles; i++) t->seen[i] = ~now[i];
        for (uint32_t i = 0; i < tiles; i++) changed += t->seen[i] != now[i];
        int by = t->drawn && !t->mixed && changed > 8 ? shift_since(t->past, pile.looks, pile.count) : 0;
        if (by) {
            name_tiles(t->past->at, t->past->count, base, t->w, t->h, by, old);
            slide(&g, t->seen, now, old, by, done);
        }
        size_t area = 0;
        for (Box b; next_box(t->seen, now, done, t->w, t->h, &at, &b);) {
            area += (size_t)(b.x1 - b.x0) * (size_t)(b.y1 - b.y0);
            for (int y = b.y0; y < b.y1; y += STRIP) box[boxes++] = (Box){ b.x0, y, b.x1, y + STRIP < b.y1 ? y + STRIP : b.y1 };
        }
        const Page *page = &g;
        const Item *items = pile.at;
        const Look *looks = pile.looks;
        uint32_t count = pile.count;
        share(boxes, area, ^(size_t i) { paint_box(page, items, looks, count, clear, box[i]); });
        memcpy(t->seen, now, tiles * sizeof *now);
        t->drawn = true;
        t->mixed = false;
        Past was = *t->past;
        *t->past = (Past){ pile.looks, pile.count, pile.room };
        pile.looks = was.room >= pile.room ? was.at : realloc(was.at, pile.room * sizeof *pile.looks);
        if (!pile.looks) { free(pile.at); pile = (Pile){ 0 }; }
    }
    free(now);
    free(done);
    free(box);
}

static void paint_over(Texture t, const Uniforms *u, const Draw *draws, uint32_t n) {
    static __thread Pile pile;
    Page g = page_of(t, u, draws, n);
    if (!gather(&g, &pile, draws, n, false) || pile.count == 0) return;
    uint32_t cols = across(t->w);
    size_t area = 0;
    for (uint32_t i = 0; i < pile.count; i++) {
        const Item *o = &pile.at[i];
        area += (size_t)(o->x1 - o->x0) * (size_t)(o->y1 - o->y0);
        for (int y = o->y0 / TILE; y <= (o->y1 - 1) / TILE; y++)
            for (int x = o->x0 / TILE; x <= (o->x1 - 1) / TILE; x++) t->seen[(uint32_t)y * cols + (uint32_t)x] = 0;
    }
    t->mixed = true;
    const Page *page = &g;
    const Item *items = pile.at;
    uint32_t count = pile.count;
    share((t->h + STRIP - 1) / STRIP, area, ^(size_t s) {
        int y0 = (int)s * STRIP, y1 = y0 + STRIP < (int)page->h ? y0 + STRIP : (int)page->h;
        paint_box(page, items, NULL, count, all(0.0f), (Box){ 0, y0, (int)page->w, y1 });
    });
}

@class BloodPaintDevice;

@interface BloodPaintTexture : NSObject {
@public
    struct WGPUTextureImpl t;
    Past past;
    bool canvas, flipped, lent;
}
@property (nonatomic, readonly) NSUInteger width, height, textureType;
@property (nonatomic, readonly) MTLPixelFormat pixelFormat;
@property (nonatomic, readonly) MTLTextureUsage usage;
@property (nonatomic, readonly) BloodPaintDevice *device;
@property (nonatomic, getter=isFramebufferOnly) BOOL framebufferOnly;
@end

static bool opaque(const uint8_t *from, uint32_t w, uint32_t h, size_t stride) {
    for (uint32_t y = 0; y < h; y++)
        for (uint32_t x = 0; x < w; x++) if (from[y * stride + x * 4 + 3] != 255) return false;
    return true;
}
static bool empty(const uint8_t *from, size_t row, uint32_t rows, size_t stride) {
    for (uint32_t y = 0; y < rows; y++)
        for (size_t x = 0; x < row; x++) if (from[y * stride + x]) return false;
    return true;
}

@implementation BloodPaintTexture
- (instancetype)initWithWidth:(NSUInteger)w height:(NSUInteger)h format:(MTLPixelFormat)format usage:(MTLTextureUsage)usage memory:(void *)memory pitch:(uint32_t)pitch {
    if (!(self = [super init]) || w == 0 || h == 0 || w > SIDE || h > SIDE) return nil;
    bool srgb = format == MTLPixelFormatBGRA8Unorm_sRGB || format == MTLPixelFormatRGBA8Unorm_sRGB;
    canvas = srgb && (usage & MTLTextureUsageRenderTarget);
    flipped = srgb && !canvas && format == MTLPixelFormatBGRA8Unorm_sRGB;
    lent = memory != NULL;
    _pixelFormat = format;
    _usage = usage;
    t = (struct WGPUTextureImpl){ .refs = 1, .w = (uint32_t)w, .h = (uint32_t)h, .bytes = format == MTLPixelFormatR8Unorm ? 1 : 4, .data = memory, .id = new_id(), .past = &past, .pitch = memory ? pitch : (uint32_t)w };
    if (canvas) t.seen = calloc(across(t.w) * across(t.h), sizeof *t.seen);
    if (!memory && (canvas || !srgb)) t.data = calloc((size_t)w * h, (size_t)t.bytes);
    return (canvas && !t.seen) || (!t.data && (canvas || !srgb)) ? nil : self;
}
- (void)dealloc {
    if (!lent) free(t.data);
    free(t.seen);
    free(past.at);
}
- (NSUInteger)width { return t.w; }
- (NSUInteger)height { return t.h; }
- (NSUInteger)textureType { return MTLTextureType2D; }
- (BloodPaintDevice *)device { return blood_paint_device(); }
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)state { (void)state; return MTLPurgeableStateNonVolatile; }
- (void)takePicture:(const uint8_t *)from stride:(size_t)stride {
    free(t.data);
    t.bytes = opaque(from, t.w, t.h, stride) ? 3 : 4;
    t.data = malloc((size_t)t.w * t.h * (size_t)t.bytes);
    uint8_t *to = t.data;
    for (uint32_t y = 0; to && y < t.h; y++)
        for (uint32_t x = 0; x < t.w; x++, to += t.bytes) {
            const uint8_t *p = from + y * stride + x * 4;
            to[0] = p[flipped ? 2 : 0];
            to[1] = p[1];
            to[2] = p[flipped ? 0 : 2];
            if (t.bytes == 4) to[3] = p[3];
        }
    t.id = new_id();
}
- (void)replaceRegion:(MTLRegion)r mipmapLevel:(NSUInteger)level withBytes:(const void *)from bytesPerRow:(NSUInteger)stride {
    (void)level;
    uint32_t x = (uint32_t)r.origin.x, y = (uint32_t)r.origin.y, w = (uint32_t)r.size.width, h = (uint32_t)r.size.height;
    if (canvas || x > t.w || w > t.w - x || y > t.h || h > t.h - y) return;
    if (_pixelFormat == MTLPixelFormatRGBA8Unorm_sRGB || flipped) {
        if (w == t.w && h == t.h) [self takePicture:from stride:stride];
        return;
    }
    size_t row = (size_t)w * (size_t)t.bytes;
    if (y >= t.wet && empty(from, row, h, stride)) return;
    for (uint32_t i = 0; i < h; i++) memcpy(t.data + ((size_t)(y + i) * t.w + x) * (size_t)t.bytes, (const uint8_t *)from + i * stride, row);
    if (y + h > t.wet) t.wet = y + h;
}
- (void)getBytes:(void *)to bytesPerRow:(NSUInteger)stride fromRegion:(MTLRegion)r mipmapLevel:(NSUInteger)level {
    (void)level;
    if (!t.data || (t.bytes == 3) || r.origin.x + r.size.width > t.w || r.origin.y + r.size.height > t.h) return;
    for (NSUInteger y = 0; y < r.size.height; y++)
        memcpy((uint8_t *)to + y * stride, t.data + ((r.origin.y + y) * t.pitch + r.origin.x) * (size_t)t.bytes, r.size.width * (size_t)t.bytes);
}
- (void)wipe {
    memset(t.data, 0, (size_t)t.wet * t.w * (size_t)t.bytes);
    t.wet = 0;
}
@end

@interface BloodPaintBuffer : NSObject
@property (nonatomic, readonly) void *contents;
@property (nonatomic, readonly) NSUInteger length;
@end
@implementation BloodPaintBuffer
- (instancetype)initWithLength:(NSUInteger)length {
    if (!(self = [super init])) return nil;
    _length = length;
    _contents = calloc(1, length ? length : 1);
    return _contents ? self : nil;
}
- (void)dealloc { free(_contents); }
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)state { (void)state; return MTLPurgeableStateNonVolatile; }
@end

@interface BloodPaintFunction : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, readonly) MTLFunctionType functionType;
@end
@implementation BloodPaintFunction
- (MTLFunctionType)functionType { return [_name containsString:@"vs"] ? MTLFunctionTypeVertex : MTLFunctionTypeFragment; }
- (BloodPaintDevice *)device { return blood_paint_device(); }
@end

@interface BloodPaintLibrary : NSObject
@property (nonatomic, readonly) BloodPaintDevice *device;
@end
@implementation BloodPaintLibrary
- (BloodPaintDevice *)device { return blood_paint_device(); }
- (id)newFunctionWithName:(NSString *)name {
    BloodPaintFunction *f = [BloodPaintFunction new];
    f.name = name;
    return f;
}
@end

@interface BloodPaintPipeline : NSObject {
@public
    enum Kind kind;
}
@end
@implementation BloodPaintPipeline
@end

@interface BloodPaintDrawable : NSObject
@property (nonatomic, readonly) BloodPaintTexture *texture;
- (void)present;
@end

@interface BloodPaintEncoder : NSObject {
    BloodPaintTexture *into, *picture;
    bool keep;
    enum Kind kind;
    const uint8_t *list;
    const Quad *quads;
    const Clip *clips;
    uint32_t clip_count, quad_ix, count, room, frosts;
    float step[2];
    Uniforms uniforms;
    Pane pane;
    Frost frost[8];
    Draw *draws;
}
@end
@implementation BloodPaintEncoder
- (instancetype)initWithPass:(MTLRenderPassDescriptor *)pass {
    if (!(self = [super init])) return nil;
    into = (id)pass.colorAttachments[0].texture;
    keep = pass.colorAttachments[0].loadAction == MTLLoadActionLoad;
    return into ? self : nil;
}
- (void)dealloc { free(draws); }
- (void)setRenderPipelineState:(BloodPaintPipeline *)p { kind = p->kind; }
- (void)setVertexBuffer:(BloodPaintBuffer *)b offset:(NSUInteger)at atIndex:(NSUInteger)i { if (i == 0) list = (const uint8_t *)b.contents + at; }
- (void)setVertexBytes:(const void *)from length:(NSUInteger)n atIndex:(NSUInteger)i {
    if (i == 1 && n == sizeof uniforms) memcpy(&uniforms, from, n);
    if (i == 0 && n == sizeof pane) memcpy(&pane, from, n);
}
- (void)setFragmentBuffer:(BloodPaintBuffer *)b offset:(NSUInteger)at atIndex:(NSUInteger)i {
    if (i == 1) quads = (const void *)((const uint8_t *)b.contents + at);
    if (i != 2) return;
    clips = (const void *)((const uint8_t *)b.contents + at);
    clip_count = (uint32_t)((b.length - at) / sizeof(Clip));
}
- (void)setFragmentBytes:(const void *)from length:(NSUInteger)n atIndex:(NSUInteger)i {
    if (i == 0 && n == sizeof step) memcpy(step, from, n);
    if (i == 3 && n == sizeof quad_ix) memcpy(&quad_ix, from, n);
}
- (void)setFragmentTexture:(BloodPaintTexture *)t atIndex:(NSUInteger)i { if (i == 0) picture = t; }
- (void)add:(Draw)d {
    if (count == room) {
        Draw *more = realloc(draws, (room + 64) * sizeof *more);
        if (!more) return;
        draws = more;
        room += 64;
    }
    d.texture = picture ? &picture->t : NULL;
    d.clips = clips;
    d.clip_count = clip_count;
    draws[count++] = d;
}
- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)n instanceCount:(NSUInteger)many baseInstance:(NSUInteger)first {
    (void)type;
    (void)start;
    (void)n;
    if (list) [self add:(Draw){ .kind = kind, .at = list + first * SIZES[kind], .count = (uint32_t)many }];
}
- (void)drawPrimitives:(MTLPrimitiveType)type vertexStart:(NSUInteger)start vertexCount:(NSUInteger)n {
    (void)type;
    (void)start;
    (void)n;
    if (kind == BLURS && picture && picture->t.data) blur(&picture->t, &into->t, step[0], step[1]);
    if (kind != FROSTS || !quads || !picture || frosts == sizeof frost / sizeof *frost) return;
    frost[frosts] = (Frost){ pane, &quads[quad_ix], &picture->t, clips, clip_count };
    uniforms = (Uniforms){ { pane.viewport[0], pane.viewport[1] }, pane.scale, 0 };
    [self add:(Draw){ .kind = FROSTS, .at = (const void *)&frost[frosts++], .count = 1 }];
}
- (void)endEncoding {
    if (!into->canvas) { if (!keep) [into wipe]; return; }
    if (kind == BLURS) return;
    if (keep) paint_over(&into->t, &uniforms, draws, count);
    else paint_fresh(&into->t, &uniforms, draws, count);
}
@end

@interface BloodPaintCopier : NSObject
@end
@implementation BloodPaintCopier
- (void)copyFromBuffer:(BloodPaintBuffer *)from sourceOffset:(NSUInteger)at sourceBytesPerRow:(NSUInteger)stride sourceBytesPerImage:(NSUInteger)all_bytes sourceSize:(MTLSize)size toTexture:(BloodPaintTexture *)to destinationSlice:(NSUInteger)slice destinationLevel:(NSUInteger)level destinationOrigin:(MTLOrigin)origin {
    (void)all_bytes;
    (void)slice;
    [to replaceRegion:MTLRegionMake2D(origin.x, origin.y, size.width, size.height) mipmapLevel:level withBytes:(const uint8_t *)from.contents + at bytesPerRow:stride];
}
- (void)copyFromTexture:(BloodPaintTexture *)from sourceSlice:(NSUInteger)slice sourceLevel:(NSUInteger)level sourceOrigin:(MTLOrigin)at sourceSize:(MTLSize)size toTexture:(BloodPaintTexture *)to destinationSlice:(NSUInteger)to_slice destinationLevel:(NSUInteger)to_level destinationOrigin:(MTLOrigin)origin {
    (void)slice;
    (void)level;
    (void)to_slice;
    [to replaceRegion:MTLRegionMake2D(origin.x, origin.y, size.width, size.height) mipmapLevel:to_level withBytes:from->t.data + (at.y * from->t.w + at.x) * (size_t)from->t.bytes bytesPerRow:(NSUInteger)from->t.w * (NSUInteger)from->t.bytes];
}
- (void)synchronizeResource:(id)resource { (void)resource; }
- (void)endEncoding {}
@end

@interface BloodPaintCommands : NSObject {
    NSMutableArray<BloodPaintDrawable *> *shown;
    NSMutableArray<void (^)(id)> *after;
}
@property (nonatomic, readonly) MTLCommandBufferStatus status;
@property (nonatomic, readonly) NSError *error;
@end
@implementation BloodPaintCommands
- (id)renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor *)pass { return [[BloodPaintEncoder alloc] initWithPass:pass]; }
- (id)blitCommandEncoder { return [BloodPaintCopier new]; }
- (void)presentDrawable:(BloodPaintDrawable *)d {
    if (!shown) shown = [NSMutableArray new];
    [shown addObject:d];
}
- (void)addCompletedHandler:(void (^)(id))block {
    if (!after) after = [NSMutableArray new];
    [after addObject:block];
}
- (void)commit {
    _status = MTLCommandBufferStatusCompleted;
    for (BloodPaintDrawable *d in shown) [d present];
    for (void (^block)(id) in after) block(self);
    shown = nil;
    after = nil;
}
- (void)waitUntilScheduled {}
- (void)waitUntilCompleted {}
@end

@interface BloodPaintQueue : NSObject
@end
@implementation BloodPaintQueue
- (id)commandBuffer { return [BloodPaintCommands new]; }
@end

@interface BloodPaintDevice : NSObject
@property (nonatomic, readonly) NSUInteger maxBufferLength;
@property (nonatomic, readonly) uint64_t registryID;
@property (nonatomic, readonly) BOOL hasUnifiedMemory;
@end
@implementation BloodPaintDevice
- (NSUInteger)maxBufferLength { return 1u << 30; }
- (uint64_t)registryID { return 1; }
- (BOOL)hasUnifiedMemory { return YES; }
- (id)newCommandQueue { return [BloodPaintQueue new]; }
- (id)newBufferWithLength:(NSUInteger)length options:(MTLResourceOptions)options {
    (void)options;
    return [[BloodPaintBuffer alloc] initWithLength:length];
}
- (id)newTextureWithDescriptor:(MTLTextureDescriptor *)d { return [[BloodPaintTexture alloc] initWithWidth:d.width height:d.height format:d.pixelFormat usage:d.usage memory:NULL pitch:0]; }
- (id)newTextureWithDescriptor:(MTLTextureDescriptor *)d iosurface:(IOSurfaceRef)surface plane:(NSUInteger)plane {
    (void)d;
    (void)surface;
    (void)plane;
    return nil;
}
- (id)newLibraryWithData:(dispatch_data_t)data error:(NSError **)error {
    (void)data;
    (void)error;
    return [BloodPaintLibrary new];
}
- (id)newLibraryWithSource:(NSString *)source options:(MTLCompileOptions *)options error:(NSError **)error {
    (void)source;
    (void)options;
    if (error) *error = [NSError errorWithDomain:@"BloodPaint" code:1 userInfo:@{ NSLocalizedDescriptionKey: @"the processor draws this window, so it runs no shaders" }];
    return nil;
}
- (id)newRenderPipelineStateWithDescriptor:(MTLRenderPipelineDescriptor *)d error:(NSError **)error {
    static const struct { const char *name; enum Kind kind; } KNOWN[] = {
        { "quad_fs", QUADS }, { "tri_fs", TRIS }, { "glyph_fs", GLYPHS }, { "color_glyph_fs", TINTS }, { "icon_fs", ICONS }, { "stroke_fs", STROKES }, { "image_fs", PICTURES }, { "fs_blur", BLURS }, { "fs_frosted", FROSTS },
    };
    const char *name = ((BloodPaintFunction *)(id)d.fragmentFunction).name.UTF8String;
    for (size_t i = 0; name && i < sizeof KNOWN / sizeof *KNOWN; i++)
        if (strcmp(KNOWN[i].name, name) == 0) {
            BloodPaintPipeline *p = [BloodPaintPipeline new];
            p->kind = KNOWN[i].kind;
            return p;
        }
    if (error) *error = [NSError errorWithDomain:@"BloodPaint" code:2 userInfo:@{ NSLocalizedDescriptionKey: @"no painter stands in for this shader" }];
    return nil;
}
@end

id blood_paint_device(void) {
    static BloodPaintDevice *only;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ only = [BloodPaintDevice new]; });
    return only;
}

@interface BloodPaintFrame : NSObject {
@public
    IOSurfaceRef surface;
    BloodPaintTexture *texture;
    uint64_t used;
}
@end
@implementation BloodPaintFrame
- (instancetype)initWithWidth:(uint32_t)w height:(uint32_t)h {
    if (!(self = [super init])) return nil;
    size_t row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, (size_t)w * 4), size = IOSurfaceAlignProperty(kIOSurfaceAllocSize, row * h);
    NSDictionary *want = @{
        (__bridge id)kIOSurfaceWidth: @(w), (__bridge id)kIOSurfaceHeight: @(h), (__bridge id)kIOSurfaceBytesPerElement: @4,
        (__bridge id)kIOSurfaceBytesPerRow: @(row), (__bridge id)kIOSurfaceAllocSize: @(size), (__bridge id)kIOSurfacePixelFormat: @((uint32_t)'BGRA'),
    };
    surface = IOSurfaceCreate((__bridge CFDictionaryRef)want);
    if (!surface) return nil;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CFPropertyListRef named = srgb ? CGColorSpaceCopyPropertyList(srgb) : NULL;
    if (named) { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, named); CFRelease(named); }
    if (srgb) CGColorSpaceRelease(srgb);
    texture = [[BloodPaintTexture alloc] initWithWidth:w height:h format:MTLPixelFormatBGRA8Unorm_sRGB usage:MTLTextureUsageRenderTarget memory:IOSurfaceGetBaseAddress(surface) pitch:(uint32_t)(IOSurfaceGetBytesPerRow(surface) / 4)];
    return texture ? self : nil;
}
- (void)dealloc { if (surface) CFRelease(surface); }
- (void)copyFrom:(BloodPaintFrame *)from {
    struct WGPUTextureImpl *t = &texture->t, *f = &from->texture->t;
    if (!f->drawn || f->w != t->w || f->h != t->h || f->pitch != t->pitch) return;
    Look *looks = malloc((f->past->count + 1) * sizeof *looks);
    if (!looks) return;
    IOSurfaceLock(from->surface, kIOSurfaceLockReadOnly, NULL);
    memcpy(t->data, IOSurfaceGetBaseAddress(from->surface), (size_t)f->pitch * f->h * 4);
    IOSurfaceUnlock(from->surface, kIOSurfaceLockReadOnly, NULL);
    memcpy(t->seen, f->seen, across(f->w) * across(f->h) * sizeof *f->seen);
    memcpy(looks, f->past->at, f->past->count * sizeof *looks);
    free(t->past->at);
    *t->past = (Past){ looks, f->past->count, f->past->count + 1 };
    t->drawn = true;
    t->mixed = f->mixed;
}
@end

@interface BloodPaintDrawable () {
@public
    BloodPaintLayer *layer;
    BloodPaintFrame *frame;
    bool open;
}
@end

@interface BloodPaintLayer () {
@public
    BloodPaintFrame *frames[3], *front;
    uint64_t turn;
    bool resting;
}
- (void)show:(BloodPaintFrame *)f;
@end

@implementation BloodPaintDrawable
- (BloodPaintTexture *)texture { return frame->texture; }
- (void)close {
    if (open) IOSurfaceUnlock(frame->surface, 0, NULL);
    open = false;
}
- (void)present {
    if (!open) return;
    [self close];
    [layer show:frame];
}
- (void)dealloc { [self close]; }
@end

@implementation BloodPaintLayer
- (void)display {}
- (void)setDrawableSize:(CGSize)size {
    if (size.width < 1 || size.height < 1 || CGSizeEqualToSize(size, _drawableSize)) return;
    _drawableSize = size;
    for (int i = 0; i < 3; i++) frames[i] = nil;
    front = nil;
}
- (BloodPaintFrame *)spare {
    BloodPaintFrame *best = nil;
    for (int i = 0; i < 3; i++)
        if (frames[i] && frames[i] != front && !IOSurfaceIsInUse(frames[i]->surface) && (!best || frames[i]->used > best->used)) best = frames[i];
    if (best) return best;
    for (int i = 0; i < 3; i++)
        if (!frames[i]) {
            best = [[BloodPaintFrame alloc] initWithWidth:(uint32_t)round(_drawableSize.width) height:(uint32_t)round(_drawableSize.height)];
            if (!best) return nil;
            IOSurfaceLock(best->surface, 0, NULL);
            if (front) [best copyFrom:front];
            IOSurfaceUnlock(best->surface, 0, NULL);
            return frames[i] = best;
        }
    return nil;
}
- (id)nextDrawable {
    if (_drawableSize.width < 1 || _drawableSize.height < 1) return nil;
    BloodPaintFrame *f = [self spare];
    for (int i = 0; !f && i < WAIT_MS * 2; i++) {
        usleep(500);
        f = [self spare];
    }
    if (!f || IOSurfaceLock(f->surface, 0, NULL) != kIOReturnSuccess) return nil;
    f->texture->t.data = IOSurfaceGetBaseAddress(f->surface);
    f->texture.framebufferOnly = _framebufferOnly;
    BloodPaintDrawable *d = [BloodPaintDrawable new];
    d->layer = self;
    d->frame = f;
    d->open = true;
    return d;
}
- (void)show:(BloodPaintFrame *)f {
    f->used = ++turn;
    front = f;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.contents = (__bridge id)f->surface;
    [CATransaction commit];
    [self restLater];
}
- (void)restLater {
    if (resting) return;
    resting = true;
    uint64_t seen = turn;
    __weak BloodPaintLayer *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)REST_MS * 1000000), dispatch_get_main_queue(), ^{
        BloodPaintLayer *layer = weak;
        if (!layer) return;
        layer->resting = false;
        if (layer->turn != seen) { [layer restLater]; return; }
        for (int i = 0; i < 3; i++) if (layer->frames[i] != layer->front) layer->frames[i] = nil;
    });
}
@end
