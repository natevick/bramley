#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#ifdef __APPLE__
#include <arm_neon.h>
#define MAC 1
#define MAC_TEXTURE bool mixed; uint32_t pitch, wet;
#define MAC_PAGE uint32_t pitch;
#define PITCH(g) (g)->pitch
#else
#include <emmintrin.h>
#define MAC 0
#define MAC_TEXTURE
#define MAC_PAGE
#define PITCH(g) (g)->w
#endif

typedef float V __attribute__((vector_size(16)));
typedef struct { float x, y; } P;

typedef struct { float rect[4], clip[4]; uint32_t kind, flags; uint16_t radii[4], border[4], fill[4], ink[4], shadow[4]; } Quad;
typedef struct { float a[2], b[2], c[2]; uint16_t ink_a[4], ink_b[4], ink_c[4]; uint32_t info[4]; } Tri;
typedef struct { float pos[2]; uint16_t color[4], size[2], uv_pos[2], uv_size[2]; uint32_t clip_ix; } Glyph;
typedef struct { float ctrl[4], end_w[4]; uint16_t arc[4], ink[4]; uint32_t info[4]; } Stroke;
typedef struct { float rect[4], clip[4], uv[4]; uint16_t tint[4]; uint32_t image, flags; } Photo;
typedef struct { float rect[4], radii[4]; } Clip;
typedef struct { float viewport[2], scale; uint32_t frame; } Uniforms;
_Static_assert(sizeof(Quad) == 80 && sizeof(Tri) == 64 && sizeof(Glyph) == 32 && sizeof(Stroke) == 64 && sizeof(Photo) == 64 && sizeof(Clip) == 32, "the toolkit's layouts");

enum { TILE = 32 };
enum Kind { QUADS, HOLES, GLYPHS, STROKES, PICTURES, TRIS, TINTS, ICONS, FROSTS, BLURS };

typedef struct { int16_t x0, y0, x1, y1; } Area;
typedef struct { uint64_t look, fill, clip; int32_t y, clip_y; Area box, full, plain, open; bool pinned, solid, common; } Look;
typedef struct { Look *at; uint32_t count, room; } Past;

struct Shm;
struct WGPUTextureImpl { int refs; uint32_t w, h; int bytes; uint8_t *data; uint64_t id, *seen; Past *past; struct Shm *shm; bool drawn; MAC_TEXTURE };
typedef struct WGPUTextureImpl *Texture;

typedef struct { enum Kind kind; const void *at; Texture texture; int x0, y0, x1, y1; Area full; } Item;
typedef struct { int x0, y0, x1, y1; } Box;

typedef struct {
    uint32_t *px;
    uint32_t w, h;
    MAC_PAGE
    float sx, sy, ux, uy, scale, aa;
    const Clip *clips;
    uint32_t clip_count;
    Texture atlas;
} Page;

static float linear[256];
static uint8_t encoded[6656], brief[8192];
static uint64_t lanes[3][256];

static float from_srgb(float c) { return c <= 0.04045f ? c / 12.92f : powf((c + 0.055f) / 1.055f, 2.4f); }
static float to_srgb(float l) { return l <= 0.0031308f ? l * 12.92f : 1.055f * powf(l, 1.0f / 2.4f) - 0.055f; }

__attribute__((constructor)) static void tables(void) {
    for (int i = 0; i < 256; i++) linear[i] = from_srgb((float)i / 255.0f);
    for (int k = 0; k < 3; k++) for (int i = 0; i < 256; i++) lanes[k][i] = (uint64_t)(linear[i] * 32767.0f + 0.5f) << (16 * k);
    for (int i = 0; i < 8192; i++) brief[i] = (uint8_t)(to_srgb(((float)i * 4.0f + 1.5f) / 32767.0f) * 255.0f + 0.5f);
    for (uint32_t i = 0; i < sizeof encoded; i++) {
        uint32_t bits = 0x39000000u + (i << 14) + 0x2000u;
        float f;
        memcpy(&f, &bits, 4);
        encoded[i] = (uint8_t)(to_srgb(f) * 255.0f + 0.5f);
    }
}

static inline uint32_t encode(float f) {
    if (!(f > 0x1p-13f)) return 0;
    if (f >= 1.0f) return 255;
    uint32_t bits;
    memcpy(&bits, &f, 4);
    return encoded[(bits - 0x39000000u) >> 14];
}

static inline float half(uint16_t h) {
    uint32_t e = (h >> 10) & 31u, m = h & 1023u, bits;
    float f;
    if (e == 0) f = (float)m * 0x1p-24f;
    else {
        bits = (e == 31u ? 0x7F800000u : (e + 112u) << 23) | m << 13;
        memcpy(&f, &bits, 4);
    }
    return h & 0x8000u ? -f : f;
}
static inline V half4(const uint16_t h[4]) { return (V){ half(h[0]), half(h[1]), half(h[2]), half(h[3]) }; }
static inline V all(float f) { return (V){ f, f, f, f }; }
static inline float clampf(float f, float lo, float hi) { return f < lo ? lo : f > hi ? hi : f; }
static inline float unit(float f) { return clampf(f, 0.0f, 1.0f); }
static inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
static inline float smooth(float a, float b, float x) { float t = unit((x - a) / (b - a)); return t * t * (3.0f - 2.0f * t); }
static inline float maxf(float a, float b) { return a > b ? a : b; }
static inline float minf(float a, float b) { return a < b ? a : b; }
static inline float hyp(float x, float y) { return sqrtf(x * x + y * y); }

static inline V load(uint32_t d) { return (V){ linear[d >> 16 & 255], linear[d >> 8 & 255], linear[d & 255], (float)(d >> 24) * (1.0f / 255.0f) }; }
static inline uint32_t store(V c) { return encode(c[0]) << 16 | encode(c[1]) << 8 | encode(c[2]) | (uint32_t)(unit(c[3]) * 255.0f + 0.5f) << 24; }
static inline void blend(uint32_t *px, V c) {
    if (c[3] <= 0.0005f) return;
    *px = store(c[3] >= 1.0f ? c : c + load(*px) * all(1.0f - c[3]));
}

static float ign(float x, float y) {
    float inner = 0.06711056f * x + 0.00583715f * y;
    float n = 52.9829189f * (inner - floorf(inner));
    return (n - floorf(n) - 0.5f) / 255.0f;
}
static V dither(float x, float y, V c) {
    float d = ign(x, y), a = maxf(c[3], 1e-6f);
    V out = c;
    for (int i = 0; i < 3; i++) out[i] = maxf(c[i] + d * clampf(2.27488f * powf(maxf(c[i] / a, 0.0031308f), 7.0f / 12.0f), 1.0f / 12.92f, 1.0f) * c[3], 0.0f);
    return out;
}

static bool boxed_out(const float c[4], float x, float y) {
    if (c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f && c[3] == 0.0f) return false;
    if (MAC) return !(c[2] > 0.0f) || !(c[3] > 0.0f) || x < c[0] || x >= c[0] + c[2] || y < c[1] || y >= c[1] + c[3];
    return !(c[2] > 0.0f) || !(c[3] > 0.0f) || x < c[0] || x > c[0] + c[2] || y < c[1] || y > c[1] + c[3];
}
static inline float real_radius(float r) { return r > 0.01f && r < 1e9f ? r : 0.0f; }
static float clip_cover(const Clip *k, float x, float y, float aa) {
    const float *c = k->rect;
    if (c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f && c[3] == 0.0f) return 1.0f;
    float x0 = c[0], y0 = c[1], x1 = c[0] + c[2], y1 = c[1] + c[3];
    if (!(c[2] > 0.0f && c[3] > 0.0f && c[2] < 1e9f && c[3] < 1e9f) || !(x >= x0 && x <= x1 && y >= y0 && y <= y1)) return 0.0f;
    float tl = real_radius(k->radii[0]), tr = real_radius(k->radii[1]), br = real_radius(k->radii[2]), bl = real_radius(k->radii[3]);
    if (maxf(maxf(tl, tr), maxf(br, bl)) <= 0.01f) return !MAC || (x < x1 && y < y1) ? 1.0f : 0.0f;
    float qx = maxf(x0 - x, x - x1), qy = maxf(y0 - y, y - y1);
    float d = hyp(maxf(qx, 0.0f), maxf(qy, 0.0f)) + minf(maxf(qx, qy), 0.0f);
    if (tl > 0.0f && x < x0 + tl && y < y0 + tl) d = maxf(d, hyp(x - (x0 + tl), y - (y0 + tl)) - tl);
    if (tr > 0.0f && x > x1 - tr && y < y0 + tr) d = maxf(d, hyp(x - (x1 - tr), y - (y0 + tr)) - tr);
    if (br > 0.0f && x > x1 - br && y > y1 - br) d = maxf(d, hyp(x - (x1 - br), y - (y1 - br)) - br);
    if (bl > 0.0f && x < x0 + bl && y > y1 - bl) d = maxf(d, hyp(x - (x0 + bl), y - (y1 - bl)) - bl);
    return unit(0.5f - d / (2.0f * aa));
}

typedef struct { float lo, hi; } Span;
static const Span EVERY = { -1e30f, 1e30f }, NONE = { 1.0f, 0.0f };
static Span both(Span a, Span b) { return (Span){ maxf(a.lo, b.lo), minf(a.hi, b.hi) }; }

static Span whole(float x0, float y0, float x1, float y1, float left, float right, float top, float bottom, float edge, float y) {
    if (y < y0 + edge || y > y1 - edge) return NONE;
    if (y < y0 + top || y > y1 - bottom) return (Span){ x0 + maxf(left, edge), x1 - maxf(right, edge) };
    return (Span){ x0 + edge, x1 - edge };
}
static Span box_span(const float c[4], float y) {
    if (c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f && c[3] == 0.0f) return EVERY;
    if (!(c[2] > 0.0f) || !(c[3] > 0.0f)) return NONE;
    return whole(c[0], c[1], c[0] + c[2], c[1] + c[3], 0, 0, 0, 0, 0, y);
}
static Span clip_span(const Clip *k, float y, float aa) {
    float tl = real_radius(k->radii[0]), tr = real_radius(k->radii[1]), br = real_radius(k->radii[2]), bl = real_radius(k->radii[3]);
    if (maxf(maxf(tl, tr), maxf(br, bl)) <= 0.01f || (k->rect[2] == 0.0f && k->rect[3] == 0.0f)) return box_span(k->rect, y);
    const float *c = k->rect;
    if (!(c[2] > 0.0f && c[3] > 0.0f && c[2] < 1e9f && c[3] < 1e9f)) return NONE;
    return whole(c[0], c[1], c[0] + c[2], c[1] + c[3], maxf(tl, bl), maxf(tr, br), maxf(tl, tr), maxf(bl, br), aa, y);
}
static void pixels_in(const Page *g, Span s, int x0, int x1, int *from, int *to) {
    if (!(s.hi > s.lo)) { *from = *to = x1; return; }
    float lo = ceilf(s.lo * g->sx - 0.5f + 1e-3f), hi = floorf(s.hi * g->sx - 0.5f - 1e-3f) + 1.0f;
    int a = lo > (float)x1 ? x1 : lo < (float)x0 ? x0 : (int)lo, b = hi < (float)a ? a : hi > (float)x1 ? x1 : (int)hi;
    if (a >= b) a = b = x1;
    *from = a;
    *to = b;
}

static float erf_like(float x) {
    float a = fabsf(x), t = 1.0f / (1.0f + 0.3275911f * a);
    float y = 1.0f - (((((1.061405429f * t - 1.453152027f) * t) + 1.421413741f) * t - 0.284496736f) * t + 0.254829592f) * t * expf(-a * a);
    return x > 0.0f ? y : x < 0.0f ? -y : 0.0f;
}
static float shadow_at(float px, float py, float hx, float hy, float r, float sigma, bool sharp) {
    float s = maxf(sigma * 0.5f, 0.5f), inv = 1.0f / (1.41421356f * s), ax = fabsf(px), ay = fabsf(py);
    if (sharp) {
        float gx = 0.5f * (erf_like((hx - ax) * inv) + erf_like((hx + ax) * inv));
        float gy = 0.5f * (erf_like((hy - ay) * inv) + erf_like((hy + ay) * inv));
        return unit(gx * gy);
    }
    float rad = clampf(r, 0.0f, minf(hx, hy)), qx = ax - (hx - rad), qy = ay - (hy - rad);
    float d = hyp(maxf(qx, 0.0f), maxf(qy, 0.0f)) + minf(maxf(qx, qy), 0.0f) - rad;
    float base = 0.5f * (1.0f - erf_like(d * inv)), delta = 3.0f * s * s / (2.0f * maxf(rad, 1e-3f));
    float arc = 0.6666667f * base + 0.3333333f * (0.5f * (1.0f - erf_like((d + delta) * inv))), corner = 0.0f;
    if (qx > 0.0f && qy > 0.0f) corner = 1.0f;
    else if (qy > 0.0f) corner = unit(0.5f + qx * (0.5f / s));
    else if (qx > 0.0f) corner = unit(0.5f + qy * (0.5f / s));
    return unit(mixf(base, arc, corner));
}
static float edge_distance(float px, float py, float hx, float hy, float r, bool squircle) {
    float least = minf(hx, hy), rad = minf(r, least), qx = fabsf(px) - (hx - rad), qy = fabsf(py) - (hy - rad);
    float cx = maxf(qx, 0.0f), cy = maxf(qy, 0.0f), outer;
    if (squircle && rad > 1.5f && rad < least * 0.95f && cx > 0.0f && cy > 0.0f) {
        float e = mixf(2.7f, 2.0f, smooth(0.55f, 0.95f, rad / maxf(least, 1e-4f)));
        outer = powf(powf(cx / rad, e) + powf(cy / rad, e), 1.0f / e) * rad;
    } else outer = hyp(cx, cy);
    return outer + minf(maxf(qx, qy), 0.0f) - rad;
}

typedef struct { const Quad *q; V fill, ink, border, shadow, radii; float hx, hy, widest; bool shaded; } Shape;

static float quad_clip(const Page *g, const Quad *q, float x, float y) {
    if (q->flags & 32u) return (q->flags >> 16) < g->clip_count ? clip_cover(&g->clips[q->flags >> 16], x, y, g->aa) : 0.0f;
    return boxed_out(q->clip, x, y) ? 0.0f : 1.0f;
}

static V glass(const Page *g, const Shape *s, float y, float px, float py, float d, float cover, float clip, float fx, float fy) {
    const Quad *q = s->q;
    if (cover <= 0.0005f) return all(0.0f);
    V rim = s->border, lit = s->shadow, ink = s->ink;
    bool pill = q->kind == 3u;
    float k = maxf(s->widest * 1.25f, 12.0f), kx = minf(k, maxf(s->hx * 0.85f, 2.0f)), ky = minf(k, maxf(s->hy * 0.85f, 2.0f));
    float nx = expf(-maxf(s->hx - px, 0.0f) / kx) - expf(-maxf(s->hx + px, 0.0f) / kx);
    float ny = expf(-maxf(s->hy - py, 0.0f) / ky) - expf(-maxf(s->hy + py, 0.0f) / ky);
    float len = sqrtf(nx * nx + ny * ny + 0.015f);
    nx /= len;
    ny /= len;
    float top = unit(-ny), low = unit(ny), dl = hyp(0.65f, 0.76f);
    float diag_tl = powf(unit((nx * -0.65f + ny * -0.76f) / dl), 2.1f), diag_br = powf(unit((nx * 0.65f + ny * 0.76f) / dl), 2.4f);
    V hi = { 1.0f, 1.0f, 1.0f, 0.0f };
    if (ink[3] > 0.0005f) {
        float r = unit(ink[0] / ink[3]), gr = unit(ink[1] / ink[3]), b = unit(ink[2] / ink[3]), m = maxf(maxf(r, gr), maxf(b, 0.001f));
        hi = (V){ r / m, gr / m, b / m, 0.0f };
    }
    V col = s->fill * all(cover);
    if (lit[2] > 0.0005f) {
        float sheen = expf(-unit((y - q->rect[1]) / maxf(q->rect[3], 1.0f)) * 5.2f) * lit[2] * cover, a = unit(col[3] + sheen * 0.4f);
        col += hi * all(sheen);
        col[3] = a;
    }
    if (rim[2] > 0.0005f) {
        float fresnel = expf(-maxf(-d, 0.0f) / (maxf(rim[1], 1.0f) * 0.36f)) * cover;
        float dir = pill ? 0.45f + 0.65f * top : 0.72f + 0.28f * top + 0.14f * low + lit[1] * (0.25f * diag_tl + 0.18f * diag_br);
        float v = fresnel * rim[2] * dir;
        V gc = hi * all(v);
        gc[3] = clampf(v * 0.82f, 0.0f, 0.88f);
        col = gc + col * all(1.0f - gc[3]);
    }
    float ring = unit(cover - unit(0.5f - (d + maxf(rim[0], 0.5f)) / (2.0f * g->aa)));
    if (ring > 0.0005f && ink[3] > 0.0005f) {
        float w = pill ? 0.30f + 0.85f * top : 0.45f + 0.55f * top + 0.25f * low + lit[0] * (0.35f * diag_tl + 0.22f * diag_br);
        V bc = ink * all(ring * w);
        if (!(q->flags & 16u) && rim[3] > 0.0005f) {
            float prism = rim[3] * ring * (0.35f + 0.65f * (diag_tl + diag_br)) * 0.35f;
            bc += (V){ unit(-nx) * prism, unit(fabsf(ny)) * 0.5f * prism, unit(nx) * prism, 0.0f };
        }
        col = bc + col * all(1.0f - unit(bc[3]));
    }
    col *= all(clip);
    return col[3] <= 0.0005f ? all(0.0f) : dither(fx, fy, col);
}

static V quad_at(const Page *g, const Shape *s, float x, float y, float fx, float fy) {
    const Quad *q = s->q;
    float clip = quad_clip(g, q, x, y);
    if (clip <= 0.0005f) return all(0.0f);
    float px = x - (q->rect[0] + s->hx), py = y - (q->rect[1] + s->hy), aa2 = 2.0f * g->aa;
    float rad = maxf(px > 0.0f ? (py > 0.0f ? s->radii[2] : s->radii[1]) : (py > 0.0f ? s->radii[3] : s->radii[0]), 0.0f);
    float d = edge_distance(px, py, s->hx, s->hy, rad, q->flags & 1u), cover = unit(0.5f - d / aa2);
    if (MAC && s->widest <= 0.01f) cover = x >= q->rect[0] && x < q->rect[0] + q->rect[2] && y >= q->rect[1] && y < q->rect[1] + q->rect[3] ? 1.0f : 0.0f;
    else if (s->widest <= 0.01f) cover = fabsf(px) <= s->hx && fabsf(py) <= s->hy ? 1.0f : 0.0f;
    if (q->kind == 1u) return (V){ 0.0f, 0.0f, 0.0f, cover * clip };
    if (q->kind == 4u) {
        float ux = px / maxf(s->hx, 1e-4f), uy = py / maxf(s->hy, 1e-4f), d2 = ux * ux + uy * uy;
        if (d2 >= 1.0f) return all(0.0f);
        float sigma = s->shadow[0] > 0.01f ? s->shadow[0] : 0.45f, k = 0.5f / (sigma * sigma), edge = expf(-k);
        V out = s->fill * all(unit((expf(-k * d2) - edge) / maxf(1.0f - edge, 1e-5f)) * (1.0f - d2) * clip);
        return out[3] <= 0.0005f ? all(0.0f) : dither(fx, fy, out);
    }
    if (q->kind == 2u || q->kind == 3u) return glass(g, s, y, px, py, d, cover, clip, fx, fy);
    if (q->kind == 5u) {
        if (cover <= 0.0005f) return all(0.0f);
        float t = s->shadow[0] > 0.5f ? unit((y - q->rect[1]) / maxf(q->rect[3], 1.0f)) : unit((x - q->rect[0]) / maxf(q->rect[2], 1.0f)), ra = 0.0f;
        if (s->border[0] > 0.01f && s->shadow[1] > 0.001f) ra = unit(s->shadow[1] * unit(cover - unit(0.5f - (d + s->border[0]) / aa2)));
        V out = (all(ra) + (s->fill + (s->ink - s->fill) * all(t)) * all(maxf(cover - ra, 0.0f))) * all(clip);
        return out[3] <= 0.0005f ? all(0.0f) : dither(fx, fy, out);
    }
    V under = all(0.0f), bc = all(0.0f);
    if (s->shaded) {
        float sy = py - s->shadow[1], half_s = maxf(s->shadow[0] * 0.5f, 0.5f), tx = smooth(-half_s, half_s, px), ty = smooth(-half_s, half_s, sy);
        float r = mixf(mixf(maxf(s->radii[0], 0.0f), maxf(s->radii[1], 0.0f), tx), mixf(maxf(s->radii[3], 0.0f), maxf(s->radii[2], 0.0f), tx), ty);
        under[3] = shadow_at(px, sy, s->hx, s->hy, r, s->shadow[0], s->widest <= 0.01f) * s->shadow[3];
    }
    if (s->border[0] > 0.01f && s->ink[3] > 0.001f) bc = s->ink * all(unit(cover - unit(0.5f - (d + s->border[0]) / aa2)));
    V top = bc + s->fill * all(maxf(cover - bc[3], 0.0f)), out = (top + under * all(1.0f - unit(top[3]))) * all(clip);
    if (out[3] <= 0.0005f) return all(0.0f);
    return s->shaded && top[3] < 1.0f ? dither(fx, fy, out) : out;
}

static void fill_row(uint32_t *row, int n, V c, uint8_t table[4][256], bool *ready) {
    if (c[3] >= 1.0f) {
        uint32_t v = store(c);
        for (int i = 0; i < n; i++) row[i] = v;
        return;
    }
    if (n < 16 && !*ready) {
        for (int i = 0; i < n; i++) blend(&row[i], c);
        return;
    }
    if (!*ready) {
        for (int i = 0; i < 256; i++) {
            for (int k = 0; k < 3; k++) table[k][i] = (uint8_t)encode(c[k] + linear[i] * (1.0f - c[3]));
            table[3][i] = (uint8_t)(unit(c[3] + (float)i / 255.0f * (1.0f - c[3])) * 255.0f + 0.5f);
        }
        *ready = true;
    }
    for (int i = 0; i < n; i++) {
        uint32_t d = row[i];
        row[i] = (uint32_t)table[0][d >> 16 & 255] << 16 | (uint32_t)table[1][d >> 8 & 255] << 8 | table[2][d & 255] | (uint32_t)table[3][d >> 24] << 24;
    }
}

static void paint_quad(const Page *g, const Quad *q, bool hole, Box b) {
    Shape s = { q, half4(q->fill), half4(q->ink), half4(q->border), half4(q->shadow), half4(q->radii), q->rect[2] * 0.5f, q->rect[3] * 0.5f, 0.0f, false };
    s.widest = maxf(maxf(s.radii[0], s.radii[1]), maxf(s.radii[2], s.radii[3]));
    s.shaded = q->kind == 0u && s.shadow[0] > 0.01f && s.shadow[3] > 0.001f;
    bool ringed = s.border[0] > 0.01f && s.ink[3] > 0.001f, flat = q->kind == 0u && (!s.shaded || s.fill[3] >= 1.0f), ready = false;
    float edge = (ringed ? s.border[0] : 0.0f) + g->aa * 1.01f, round = minf(s.widest, minf(s.hx, s.hy));
    static __thread uint8_t table[4][256];
    for (int y = b.y0; y < b.y1; y++) {
        uint32_t *row = g->px + (size_t)y * PITCH(g);
        float py = ((float)y + 0.5f) * g->uy;
        int from = b.x1, to = b.x1;
        if (flat) {
            Span in = whole(q->rect[0], q->rect[1], q->rect[0] + q->rect[2], q->rect[1] + q->rect[3], round, round, round, round, edge, py);
            if (!(q->flags & 32u)) in = both(in, box_span(q->clip, py));
            else if ((q->flags >> 16) < g->clip_count) in = both(in, clip_span(&g->clips[q->flags >> 16], py, g->aa));
            pixels_in(g, in, b.x0, b.x1, &from, &to);
        }
        for (int x = b.x0; x < b.x1; x++) {
            if (x == from && to > from) {
                if (s.fill[3] > 0.0005f) fill_row(row + from, to - from, s.fill, table, &ready);
                x = to - 1;
                continue;
            }
            V c = quad_at(g, &s, ((float)x + 0.5f) * g->ux, py, (float)x + 0.5f, (float)y + 0.5f);
            if (MAC && hole) { if (c[3] > 0.0005f) row[x] = store(s.fill * all(c[3]) + load(row[x]) * all(1.0f - c[3])); }
            else if (hole) { if (c[3] > 0.0005f) row[x] = store(load(row[x]) * all(1.0f - c[3])); }
            else blend(&row[x], c);
        }
    }
}

static float ink_cover(float a, float ink_lin, float ink_srgb, float bg_srgb) {
    float bg = from_srgb(bg_srgb), denom = ink_lin - bg;
    if (fabsf(denom) < 0.02f) return a;
    return unit((from_srgb(mixf(bg_srgb, ink_srgb, a)) - bg) / denom);
}
static const float *text_table(float lum, uint32_t pol) {
    static __thread struct { float lum; uint32_t pol; bool set; float at[256]; } kept[8];
    static __thread unsigned next;
    for (unsigned i = 0; i < 8; i++) if (kept[i].set && kept[i].lum == lum && kept[i].pol == pol) return kept[i].at;
    unsigned i = next++ % 8;
    float srgb = to_srgb(lum), t = smooth(0.35f, 0.65f, srgb);
    kept[i].lum = lum;
    kept[i].pol = pol;
    kept[i].set = true;
    for (int c = 0; c < 256; c++) {
        float a = (float)c / 255.0f, light = ink_cover(a, lum, srgb, 0.94f), dark = ink_cover(a, lum, srgb, 0.06f);
        kept[i].at[c] = pol == 1u ? light : pol == 2u ? dark : mixf(light, dark, t);
    }
    return kept[i].at;
}

static inline float texel(Texture t, int x, int y) {
    return x < 0 || y < 0 || x >= (int)t->w || y >= (int)t->h ? 0.0f : (float)t->data[(size_t)y * t->w + (size_t)x];
}
static void paint_glyph(const Page *g, const Glyph *t, Box b) {
    V color = half4(t->color);
    float a = maxf(color[3], 1e-6f), lum = unit((color[0] * 0.2126f + color[1] * 0.7152f + color[2] * 0.0722f) / a);
    const float *boost = text_table(lum, t->clip_ix >> 30);
    int gx = (int)floorf(t->pos[0]), gy = (int)floorf(t->pos[1]), w = (int)half(t->size[0]), h = (int)half(t->size[1]);
    int ax = (int)lrintf(half(t->uv_pos[0]) * (float)g->atlas->w), ay = (int)lrintf(half(t->uv_pos[1]) * (float)g->atlas->h);
    float mx = t->pos[0] - (float)gx, my = t->pos[1] - (float)gy, feather = (float)(t->clip_ix >> 16 & 0x3FFFu);
    bool moving = mx > 0.0f || my > 0.0f;
    uint32_t slot = t->clip_ix & 0xFFFFu;
    const Clip *k = slot < g->clip_count ? &g->clips[slot] : NULL;
    for (int y = b.y0; y < b.y1; y++) {
        uint32_t *row = g->px + (size_t)y * PITCH(g);
        float py = ((float)y + 0.5f) * g->uy, fade = 1.0f;
        if (k && feather != 0.0f) fade = unit(minf(py - k->rect[1], k->rect[1] + k->rect[3] - py) * (64.0f / feather));
        int from = b.x0, to = b.x1, j = y - gy;
        if (k) pixels_in(g, clip_span(k, py, g->aa), b.x0, b.x1, &from, &to);
        for (int x = b.x0; x < b.x1; x++) {
            int i = x - gx;
            float cov;
            if (!moving) {
                int raw = (int)texel(g->atlas, ax + i, ay + j);
                if (raw == 0) continue;
                cov = boost[raw];
            } else {
                float c00 = i < w && j < h ? texel(g->atlas, ax + i, ay + j) : 0.0f, c10 = i > 0 && j < h ? texel(g->atlas, ax + i - 1, ay + j) : 0.0f;
                float c01 = i < w && j > 0 ? texel(g->atlas, ax + i, ay + j - 1) : 0.0f, c11 = i > 0 && j > 0 ? texel(g->atlas, ax + i - 1, ay + j - 1) : 0.0f;
                float raw = mixf(mixf(c00, c10, mx), mixf(c01, c11, mx), my);
                if (raw <= 0.002f * 255.0f) continue;
                int lo = (int)raw;
                cov = lo >= 255 ? boost[255] : mixf(boost[lo], boost[lo + 1], raw - (float)lo);
            }
            if (k && (x < from || x >= to)) cov *= clip_cover(k, ((float)x + 0.5f) * g->ux, py, g->aa);
            cov *= fade;
            if (cov > 0.002f) blend(&row[x], color * all(cov));
        }
    }
}

typedef struct { int32_t at; int32_t weights; } Column;
static int32_t split(float f) { int32_t w = (int32_t)(f * 16384.0f + 0.5f); return (16384 - w) | w << 16; }
#ifdef __APPLE__
static inline int16x4_t spread(const uint8_t *p) { return vcreate_s16(lanes[0][p[0]] | lanes[1][p[1]] | lanes[2][p[2]]); }
static inline int16x4_t mixed(int16x4_t a, int16x4_t b, int32_t weights) { return vqmovn_s32(vshrq_n_s32(vmlal_n_s16(vmull_n_s16(a, (int16_t)(weights & 0xFFFF)), b, (int16_t)(weights >> 16)), 14)); }
static void scaled_row(uint32_t *to, const Column *c, int n, const uint8_t *top, const uint8_t *low, float fv) {
    int32_t down = split(fv);
    for (int x = 0; x < n; x++) {
        const uint8_t *a = top + c[x].at, *b = low + c[x].at;
        int16x4_t both = mixed(spread(a), spread(a + 3), c[x].weights);
        if (top != low) both = mixed(both, mixed(spread(b), spread(b + 3), c[x].weights), down);
        uint64_t v = vget_lane_u64(vreinterpret_u64_s16(both), 0);
        to[x] = 0xFF000000u | (uint32_t)brief[(v & 0xFFFF) >> 2] << 16 | (uint32_t)brief[(v >> 16 & 0xFFFF) >> 2] << 8 | brief[(v >> 32 & 0xFFFF) >> 2];
    }
}
#else
static inline __m128i spread(const uint8_t *p) { return _mm_cvtsi64_si128((long long)(lanes[0][p[0]] | lanes[1][p[1]] | lanes[2][p[2]])); }
static inline __m128i mixed(__m128i a, __m128i b, __m128i weights) { return _mm_srli_epi32(_mm_madd_epi16(_mm_unpacklo_epi16(a, b), weights), 14); }
static void scaled_row(uint32_t *to, const Column *c, int n, const uint8_t *top, const uint8_t *low, float fv) {
    __m128i down = _mm_set1_epi32(split(fv));
    for (int x = 0; x < n; x++) {
        const uint8_t *a = top + c[x].at, *b = low + c[x].at;
        __m128i along = _mm_set1_epi32(c[x].weights), high = mixed(spread(a), spread(a + 3), along);
        __m128i both = top == low ? high : mixed(_mm_packs_epi32(high, high), _mm_packs_epi32(mixed(spread(b), spread(b + 3), along), high), down);
        uint64_t v = (uint64_t)_mm_cvtsi128_si64(_mm_packs_epi32(both, both));
        to[x] = 0xFF000000u | (uint32_t)brief[(v & 0xFFFF) >> 2] << 16 | (uint32_t)brief[(v >> 16 & 0xFFFF) >> 2] << 8 | brief[(v >> 32 & 0xFFFF) >> 2];
    }
}
#endif

static inline V sample(const uint8_t *p, int bytes) { return (V){ linear[p[0]], linear[p[1]], linear[p[2]], bytes == 3 ? 1.0f : (float)p[3] * (1.0f / 255.0f) }; }
static void paint_picture(const Page *g, const Photo *m, Texture t, Box b) {
    V tint = half4(m->tint);
    bool plain = tint[0] == 1.0f && tint[1] == 1.0f && tint[2] == 1.0f && tint[3] == 1.0f;
    const Clip *k = m->flags & 32u && (m->flags >> 16) < g->clip_count ? &g->clips[m->flags >> 16] : NULL;
    if (m->flags & 32u && !k) return;
    float su = (m->uv[2] - m->uv[0]) / m->rect[2] * (float)t->w * g->ux, sv = (m->uv[3] - m->uv[1]) / m->rect[3] * (float)t->h * g->uy;
    float u0 = m->uv[0] * (float)t->w - 0.5f - m->rect[0] * g->sx * su, v0 = m->uv[1] * (float)t->h - 0.5f - m->rect[1] * g->sy * sv;
    int tw = (int)t->w - 1, th = (int)t->h - 1, n4 = t->bytes;
    size_t stride = (size_t)t->w * (size_t)n4;
    static __thread Column *columns;
    static __thread int room;
    bool solid = plain && n4 == 3 && tw > 0;
    if (solid && b.x1 - b.x0 > room) {
        Column *more = realloc(columns, (size_t)(b.x1 - b.x0) * sizeof *more);
        if (more) { columns = more; room = b.x1 - b.x0; }
        else solid = false;
    }
    for (int x = b.x0; solid && x < b.x1; x++) {
        float u = clampf(u0 + ((float)x + 0.5f) * su, 0.0f, (float)tw);
        int i = (int)u < tw ? (int)u : tw - 1;
        columns[x - b.x0] = (Column){ i * 3, split(u - (float)i) };
    }
    for (int y = b.y0; y < b.y1; y++) {
        uint32_t *row = g->px + (size_t)y * PITCH(g);
        float py = ((float)y + 0.5f) * g->uy, v = clampf(v0 + ((float)y + 0.5f) * sv, 0.0f, (float)th), fv = v - floorf(v);
        int iv = (int)v, from, to;
        const uint8_t *top = t->data + (size_t)iv * stride, *low = t->data + (size_t)(iv < th ? iv + 1 : iv) * stride;
        if (fv < 1.0f / 512.0f) low = top;
        else if (fv > 1.0f - 1.0f / 512.0f) top = low;
        pixels_in(g, k ? clip_span(k, py, g->aa) : box_span(m->clip, py), b.x0, b.x1, &from, &to);
        float first = u0 + ((float)b.x0 + 0.5f) * su, near = rintf(first);
        bool exact = plain && top == low && fabsf(su - 1.0f) < 1e-5f && fabsf(first - near) < 1.0f / 512.0f;
        V keep_l = all(0.0f), keep_r = all(0.0f);
        int kept = -2;
        for (int x = b.x0; x < b.x1; x++) {
            float cover = 1.0f;
            if (solid && !exact && x == from && to > from) {
                scaled_row(row + from, columns + (from - b.x0), to - from, top, low, fv);
                x = to - 1;
                continue;
            }
            if (x < from || x >= to) {
                float px = ((float)x + 0.5f) * g->ux;
                cover = k ? clip_cover(k, px, py, g->aa) : boxed_out(m->clip, px, py) ? 0.0f : 1.0f;
                if (cover <= 0.0005f) continue;
            }
            if (exact) {
                int i = (int)near + x - b.x0;
                const uint8_t *p = top + (i < 0 ? 0 : i > tw ? tw : i) * n4;
                if ((n4 == 3 || p[3] == 255) && cover >= 1.0f) { row[x] = 0xFF000000u | (uint32_t)p[0] << 16 | (uint32_t)p[1] << 8 | p[2]; continue; }
            }
            float u = clampf(u0 + ((float)x + 0.5f) * su, 0.0f, (float)tw);
            int i = (int)u, n = i < tw ? i + 1 : i;
            if (i != kept) {
                keep_l = i == kept + 1 && kept >= 0 ? keep_r : sample(top + i * n4, n4) * all(1.0f - fv) + sample(low + i * n4, n4) * all(fv);
                keep_r = sample(top + n * n4, n4) * all(1.0f - fv) + sample(low + n * n4, n4) * all(fv);
                kept = i;
            }
            V c = keep_l + (keep_r - keep_l) * all(u - (float)i);
            float a = c[3];
            c *= all(a);
            c[3] = a;
            if (!plain) c *= tint;
            blend(&row[x], c * all(cover));
        }
    }
}

static P at_curve(P a, P b, P c, float t) {
    float m = 1.0f - t;
    return (P){ m * m * a.x + 2.0f * m * t * b.x + t * t * c.x, m * m * a.y + 2.0f * m * t * b.y + t * t * c.y };
}
static float nearest(P p, P a, P b, P c) {
    float t = 0.5f;
    for (int i = 0; i < 5; i++) {
        float m = 1.0f - t, dx = 2.0f * m * (b.x - a.x) + 2.0f * t * (c.x - b.x), dy = 2.0f * m * (b.y - a.y) + 2.0f * t * (c.y - b.y);
        P o = at_curve(a, b, c, t);
        t = unit(t - ((o.x - p.x) * dx + (o.y - p.y) * dy) / (dx * dx + dy * dy + 1e-5f));
    }
    return t;
}
static float speed_sum(float x, float d2, float eps) {
    float r = sqrtf(x * x + d2), lt = 0.0f;
    if (d2 > eps && x != 0.0f) lt = d2 * (x > 0.0f ? 1.0f : -1.0f) * logf(maxf((fabsf(x) + r) / sqrtf(d2), 1.0f));
    return 0.5f * (x * r + lt);
}
static float arc_length(P a, P b, float t) {
    float c2 = a.x * a.x + a.y * a.y, a2 = b.x * b.x + b.y * b.y;
    if (a2 <= 1e-4f * c2) return t * hyp(a.x + 0.5f * t * b.x, a.y + 0.5f * t * b.y);
    float sa = sqrtf(a2), u0 = (a.x * b.x + a.y * b.y) / sa, d2 = maxf(c2 - u0 * u0, 0.0f), eps = 1e-10f * maxf(c2, a2);
    return maxf((speed_sum(u0 + sa * t, d2, eps) - speed_sum(u0, d2, eps)) / sa, 0.0f);
}
static float along(P a, P b, float total, float s) {
    if (s <= 0.0f || s >= 1.0f || total <= 1e-6f) return s;
    float goal = s * total, lo = 0.0f, hi = 1.0f, t = s;
    for (int i = 0; i < 6; i++) {
        float err = arc_length(a, b, t) - goal, speed = hyp(a.x + t * b.x, a.y + t * b.y);
        if (fabsf(err) <= 1e-5f * total) return t;
        if (err < 0.0f) lo = t; else hi = t;
        float mid = 0.5f * (lo + hi), next = speed > 1e-5f ? t - err / speed : mid;
        t = next > lo && next < hi ? next : mid;
    }
    return t;
}

typedef struct {
    const Stroke *s;
    P a, b, c, ba, bb, e0, e1;
    V ink;
    float half_w, len, aa, s0, s1, feather, period, a0, sweep, total;
    bool dashed, arc, measured, round;
} Line;

static Line line_of(const Page *g, const Stroke *s) {
    Line l = { .s = s, .a = { s->ctrl[0], s->ctrl[1] }, .b = { s->ctrl[2], s->ctrl[3] }, .c = { s->end_w[0], s->end_w[1] }, .ink = half4(s->ink),
               .half_w = s->end_w[2], .len = s->end_w[3], .aa = 0.75f / maxf(g->scale, 1.0f), .s0 = half(s->arc[0]), .s1 = half(s->arc[1]),
               .feather = half(s->arc[2]), .period = half(s->arc[3]), .arc = s->info[3] == 2u, .round = s->info[2] & 1u };
    l.dashed = (s->info[2] & 16u) && l.period > 0.01f;
    l.a0 = s->ctrl[2];
    l.sweep = s->ctrl[3] - l.a0;
    if (!l.arc && (l.s0 > 0.0f || l.s1 < 1.0f || l.feather > 0.01f || l.dashed)) {
        l.ba = (P){ l.b.x - l.a.x, l.b.y - l.a.y };
        l.bb = (P){ l.a.x - 2.0f * l.b.x + l.c.x, l.a.y - 2.0f * l.b.y + l.c.y };
        if (l.bb.x * l.bb.x + l.bb.y * l.bb.y > 1e-4f * (l.ba.x * l.ba.x + l.ba.y * l.ba.y)) {
            l.total = arc_length(l.ba, l.bb, 1.0f);
            l.measured = l.total > 1e-6f;
        }
    }
    if (l.round && l.arc) {
        float r = s->end_w[0];
        l.e0 = (P){ l.a.x + r * cosf(l.a0 + l.sweep * l.s0), l.a.y + r * sinf(l.a0 + l.sweep * l.s0) };
        l.e1 = (P){ l.a.x + r * cosf(l.a0 + l.sweep * l.s1), l.a.y + r * sinf(l.a0 + l.sweep * l.s1) };
    } else if (l.round) {
        l.e0 = at_curve(l.a, l.b, l.c, l.measured ? along(l.ba, l.bb, l.total, l.s0) : l.s0);
        l.e1 = at_curve(l.a, l.b, l.c, l.measured ? along(l.ba, l.bb, l.total, l.s1) : l.s1);
    }
    return l;
}
static V stroke_at(const Page *g, const Line *l, float x, float y, float fx, float fy) {
    const Stroke *s = l->s;
    float clip = s->info[0] != 0xFFFFFFFFu && s->info[0] < g->clip_count ? clip_cover(&g->clips[s->info[0]], x, y, g->aa) : 1.0f, d, t;
    if (clip <= 0.0005f) return all(0.0f);
    if (l->arc) {
        float vx = x - l->a.x, vy = y - l->a.y, ang = vx * vx + vy * vy >= 1e-12f ? atan2f(vy, vx) : l->a0, rel = fmodf(ang - l->a0, 6.2831853f);
        d = fabsf(hyp(vx, vy) - s->end_w[0]);
        if (l->sweep >= 0.0f) { if (rel < 0.0f) rel += 6.2831853f; }
        else if (rel > 0.0f) rel -= 6.2831853f;
        t = l->sweep == 0.0f ? 0.0f : rel / l->sweep;
    } else {
        t = nearest((P){ x, y }, l->a, l->b, l->c);
        P o = at_curve(l->a, l->b, l->c, t);
        d = hyp(x - o.x, y - o.y);
    }
    float raw = t;
    if (l->measured) t = raw <= 0.0f ? 0.0f : raw >= 1.0f ? 1.0f : unit(arc_length(l->ba, l->bb, raw) / l->total);
    if (l->round) {
        float d0 = hyp(x - l->e0.x, y - l->e0.y), d1 = hyp(x - l->e1.x, y - l->e1.y), cap = minf(d0, d1);
        if (t < l->s0 || t > l->s1) {
            if (cap > l->half_w + l->aa) return all(0.0f);
            d = cap;
            t = d0 <= d1 ? l->s0 : l->s1;
        } else d = minf(d, cap);
    } else {
        if (t < l->s0 || t > l->s1) return all(0.0f);
        if (!l->arc && l->s0 <= 0.0f && raw <= 0.0f) {
            float tx = l->b.x - l->a.x, ty = l->b.y - l->a.y;
            if (tx * tx + ty * ty < 1e-8f) { tx = l->c.x - l->a.x; ty = l->c.y - l->a.y; }
            if ((x - l->a.x) * tx + (y - l->a.y) * ty < 0.0f) return all(0.0f);
        }
        if (!l->arc && l->s1 >= 1.0f && raw >= 1.0f) {
            float tx = l->c.x - l->b.x, ty = l->c.y - l->b.y;
            if (tx * tx + ty * ty < 1e-8f) { tx = l->c.x - l->a.x; ty = l->c.y - l->a.y; }
            if ((x - l->c.x) * tx + (y - l->c.y) * ty > 0.0f) return all(0.0f);
        }
    }
    float cover = unit((l->half_w + 0.5f * l->aa - d) / maxf(l->aa, 1e-4f)) * clip, fade = 1.0f;
    if (cover <= 0.002f) return all(0.0f);
    if (l->feather > 0.01f) {
        fade = unit((t - l->s0) * maxf(l->len * g->scale, 1e-3f) / l->feather);
        fade *= fade;
    }
    if (l->dashed) {
        float along_dash = t * l->len / l->period;
        if (along_dash - floorf(along_dash) > (float)s->info[1] / 255.0f) return all(0.0f);
    }
    V out = l->ink * all(cover * fade);
    if (out[3] <= 0.0005f) return all(0.0f);
    return l->feather > 0.01f ? dither(fx, fy, out) : out;
}
static void paint_stroke(const Page *g, const Stroke *s, Box b) {
    Line l = line_of(g, s);
    for (int y = b.y0; y < b.y1; y++)
        for (int x = b.x0; x < b.x1; x++)
            blend(&g->px[(size_t)y * PITCH(g) + (size_t)x], stroke_at(g, &l, ((float)x + 0.5f) * g->ux, ((float)y + 0.5f) * g->uy, (float)x + 0.5f, (float)y + 0.5f));
}

static float side(const float a[2], const float b[2], float x, float y) { return (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]); }
static bool owned(const float a[2], const float b[2]) { return (a[1] == b[1] && b[0] > a[0]) || b[1] < a[1]; }
static void paint_tri(const Page *g, const Tri *t, Box b) {
    const float *p[3] = { t->a, t->b, t->c };
    V ink[3] = { half4(t->ink_a), half4(t->ink_b), half4(t->ink_c) };
    float area = side(p[0], p[1], p[2][0], p[2][1]);
    if (area == 0.0f) return;
    if (area < 0.0f) {
        const float *q = p[1];
        V c = ink[1];
        p[1] = p[2];
        p[2] = q;
        ink[1] = ink[2];
        ink[2] = c;
        area = -area;
    }
    const Clip *k = t->info[0] != 0xFFFFFFFFu && (t->info[0] & 0xFFFFu) < g->clip_count ? &g->clips[t->info[0] & 0xFFFFu] : NULL;
    for (int y = b.y0; y < b.y1; y++)
        for (int x = b.x0; x < b.x1; x++) {
            float px = ((float)x + 0.5f) * g->ux, py = ((float)y + 0.5f) * g->uy, w[3];
            bool in = true;
            for (int i = 0; i < 3 && in; i++) {
                const float *from = p[(i + 1) % 3], *to = p[(i + 2) % 3];
                w[i] = side(from, to, px, py);
                in = w[i] > 0.0f || (w[i] == 0.0f && owned(from, to));
            }
            if (!in) continue;
            float cover = k ? clip_cover(k, px, py, g->aa) : 1.0f;
            blend(&g->px[(size_t)y * PITCH(g) + (size_t)x], (ink[0] * all(w[0]) + ink[1] * all(w[1]) + ink[2] * all(w[2])) * all(cover / area));
        }
}

static inline uint64_t stir(uint64_t h, uint64_t v) {
    h = (h ^ v) * 0x9E3779B97F4A7C15ull;
    return h ^ h >> 29;
}
static uint64_t bytes_of(uint64_t h, const void *at, size_t n) {
    const uint8_t *p = at;
    uint64_t v = 0;
    for (; n >= 8; p += 8, n -= 8) { memcpy(&v, p, 8); h = stir(h, v); }
    if (n) { v = 0; memcpy(&v, p, n); h = stir(h, v); }
    return h;
}
static int down(float f, int most) { return f <= 0.0f || f != f ? 0 : f >= (float)most ? most : (int)floorf(f); }
static int up(float f, int most) { return f <= 0.0f || f != f ? 0 : f >= (float)most ? most : (int)ceilf(f); }
static int first_centre(float edge, int most) { return up(rintf(edge * 256.0f) / 256.0f - 0.5f, most); }
static void reach(const Page *g, Item *i, float x0, float y0, float x1, float y1) {
    i->x0 = down(x0 * g->sx, (int)g->w);
    i->y0 = down(y0 * g->sy, (int)g->h);
    i->x1 = up(x1 * g->sx, (int)g->w);
    i->y1 = up(y1 * g->sy, (int)g->h);
}
static void within(const Page *g, Item *i, const float c[4]) {
    if (c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f && c[3] == 0.0f) return;
    Item k;
    reach(g, &k, c[0], c[1], c[0] + maxf(c[2], 0.0f), c[1] + maxf(c[3], 0.0f));
    if (k.x0 > i->x0) i->x0 = k.x0;
    if (k.y0 > i->y0) i->y0 = k.y0;
    if (k.x1 < i->x1) i->x1 = k.x1;
    if (k.y1 < i->y1) i->y1 = k.y1;
}
static void within_slot(const Page *g, Item *i, uint32_t slot) {
    if (slot < g->clip_count) within(g, i, g->clips[slot].rect);
}

static void unclipped(Item *i) { i->full = (Area){ (int16_t)i->x0, (int16_t)i->y0, (int16_t)i->x1, (int16_t)i->y1 }; }
static bool place(const Page *g, Item *i) {
    if (i->kind == QUADS || i->kind == HOLES) {
        const Quad *q = i->at;
        float blur = half(q->shadow[0]), pad = q->kind == 0u && blur > 0.01f && half(q->shadow[3]) > 0.001f ? blur * 2.4f + fabsf(half(q->shadow[1])) + 2.0f : g->aa;
        reach(g, i, q->rect[0] - pad, q->rect[1] - pad, q->rect[0] + q->rect[2] + pad, q->rect[1] + q->rect[3] + pad);
        unclipped(i);
        if (!(q->flags & 32u)) within(g, i, q->clip);
        else if ((q->flags >> 16) < g->clip_count) within_slot(g, i, q->flags >> 16);
        else return false;
    } else if (i->kind == GLYPHS || (MAC && (i->kind == TINTS || i->kind == ICONS))) {
        if (MAC && (!i->texture || !i->texture->data)) return false;
        const Glyph *t = i->at;
        float x = floorf(t->pos[0]), y = floorf(t->pos[1]);
        i->x0 = down(x, (int)g->w);
        i->y0 = down(y, (int)g->h);
        i->x1 = up(x + half(t->size[0]) + (t->pos[0] > x ? 1.0f : 0.0f), (int)g->w);
        i->y1 = up(y + half(t->size[1]) + (t->pos[1] > y ? 1.0f : 0.0f), (int)g->h);
        unclipped(i);
        within_slot(g, i, t->clip_ix & 0xFFFFu);
    } else if (i->kind == STROKES) {
        const Stroke *s = i->at;
        const float *c = s->ctrl, *e = s->end_w;
        float pad = e[2] + 2.0f, r = e[0] + pad;
        if (s->info[3] == 2u) reach(g, i, c[0] - r, c[1] - r, c[0] + r, c[1] + r);
        else reach(g, i, minf(c[0], minf(c[2], e[0])) - pad, minf(c[1], minf(c[3], e[1])) - pad, maxf(c[0], maxf(c[2], e[0])) + pad, maxf(c[1], maxf(c[3], e[1])) + pad);
        unclipped(i);
        if (s->info[0] != 0xFFFFFFFFu) within_slot(g, i, s->info[0]);
    } else if (i->kind == PICTURES) {
        const Photo *m = i->at;
        if (!(m->rect[2] > 0.0f && m->rect[3] > 0.0f) || !i->texture || !i->texture->data) return false;
        i->x0 = first_centre(m->rect[0] * g->sx, (int)g->w);
        i->y0 = first_centre(m->rect[1] * g->sy, (int)g->h);
        i->x1 = first_centre((m->rect[0] + m->rect[2]) * g->sx, (int)g->w);
        i->y1 = first_centre((m->rect[1] + m->rect[3]) * g->sy, (int)g->h);
        unclipped(i);
        if (m->flags & 32u) within_slot(g, i, m->flags >> 16);
        else within(g, i, m->clip);
    } else {
        const Tri *t = i->at;
        if (MAC) reach(g, i, minf(t->a[0], minf(t->b[0], t->c[0])) - 1.5f, minf(t->a[1], minf(t->b[1], t->c[1])) - 1.5f, maxf(t->a[0], maxf(t->b[0], t->c[0])) + 1.5f, maxf(t->a[1], maxf(t->b[1], t->c[1])) + 1.5f);
        else reach(g, i, minf(t->a[0], minf(t->b[0], t->c[0])), minf(t->a[1], minf(t->b[1], t->c[1])), maxf(t->a[0], maxf(t->b[0], t->c[0])), maxf(t->a[1], maxf(t->b[1], t->c[1])));
        unclipped(i);
        if (t->info[0] != 0xFFFFFFFFu) within_slot(g, i, t->info[0] & 0xFFFFu);
    }
    return i->x0 < i->x1 && i->y0 < i->y1;
}

static const Area EVERYWHERE = { INT16_MIN, INT16_MIN, INT16_MAX, INT16_MAX }, NOWHERE = { INT16_MAX, INT16_MAX, INT16_MIN, INT16_MIN };
static int16_t near16(float f) { return (int16_t)clampf(f, -32000.0f, 32000.0f); }
static Area inside(const Page *g, const float c[4], float in) {
    return (Area){ near16(ceilf((c[0] + in) * g->sx)), near16(ceilf((c[1] + in) * g->sy)), near16(floorf((c[0] + c[2] - in) * g->sx)), near16(floorf((c[1] + c[3] - in) * g->sy)) };
}
static Area overlap(Area a, Area b) {
    return (Area){ a.x0 > b.x0 ? a.x0 : b.x0, a.y0 > b.y0 ? a.y0 : b.y0, a.x1 < b.x1 ? a.x1 : b.x1, a.y1 < b.y1 ? a.y1 : b.y1 };
}
static bool holds(Area a, int x0, int y0, int x1, int y1) { return a.x0 <= x0 && a.y0 <= y0 && a.x1 >= x1 && a.y1 >= y1; }
static int32_t fine(float px) { return (int32_t)lrintf(clampf(px, -4e6f, 4e6f) * 256.0f); }

static void clipped(const Page *g, Look *l, const float c[4], const float radii[4]) {
    if (c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f && c[3] == 0.0f) { l->open = EVERYWHERE; return; }
    const float shape[7] = { c[0], c[2], c[3], radii ? radii[0] : 0.0f, radii ? radii[1] : 0.0f, radii ? radii[2] : 0.0f, radii ? radii[3] : 0.0f };
    float most = maxf(maxf(real_radius(shape[3]), real_radius(shape[4])), maxf(real_radius(shape[5]), real_radius(shape[6])));
    l->clip = bytes_of(11, shape, sizeof shape);
    l->clip_y = fine(c[1] * g->sy);
    l->open = c[2] > 0.0f && c[3] > 0.0f && c[2] < 1e9f && c[3] < 1e9f ? inside(g, c, most > 0.01f ? most + g->aa : 0.0f) : NOWHERE;
}
static void clipped_by(const Page *g, Look *l, uint32_t slot) {
    if (slot < g->clip_count) clipped(g, l, g->clips[slot].rect, g->clips[slot].radii);
    else l->open = NOWHERE;
}

uint64_t blood_paint_texels(uint64_t h, const Glyph *t, Texture from, int edge);
void blood_paint_other(const Page *g, const Item *i, Box b);

static Look look_of(const Page *g, const Item *i) {
    Look l = { .look = 0x1234567u + (uint64_t)i->kind, .box = { (int16_t)i->x0, (int16_t)i->y0, (int16_t)i->x1, (int16_t)i->y1 }, .full = i->full, .plain = NOWHERE, .open = EVERYWHERE };
    if (i->kind == QUADS || i->kind == HOLES) {
        Quad q = *(const Quad *)i->at;
        if (q.flags & 32u) clipped_by(g, &l, q.flags >> 16);
        else clipped(g, &l, q.clip, NULL);
        bool shaded = half(q.shadow[0]) > 0.01f && half(q.shadow[3]) > 0.001f, ringed = half(q.border[0]) > 0.01f && half(q.ink[3]) > 0.001f;
        l.pinned = i->kind == QUADS && (q.kind > (MAC ? 1u : 0u) || shaded);
        l.y = fine(q.rect[1] * g->sy);
        if (i->kind == QUADS && q.kind == 0u && (!shaded || half(q.fill[3]) >= 1.0f)) {
            float in = maxf(maxf(maxf(half(q.radii[0]), half(q.radii[1])), maxf(half(q.radii[2]), half(q.radii[3]))), (ringed ? half(q.border[0]) : 0.0f) + g->aa * 1.01f);
            l.plain = overlap(inside(g, q.rect, in), l.open);
            l.fill = bytes_of(13, q.fill, sizeof q.fill);
            l.solid = half(q.fill[3]) >= 1.0f;
        }
        q.rect[1] = 0.0f;
        memset(q.clip, 0, sizeof q.clip);
        q.flags &= 0xFFFFu;
        l.look = bytes_of(l.look, &q, sizeof q);
    } else if (i->kind == PICTURES) {
        Photo m = *(const Photo *)i->at;
        if (m.flags & 32u) clipped_by(g, &l, m.flags >> 16);
        else clipped(g, &l, m.clip, NULL);
        l.y = fine(m.rect[1] * g->sy);
        l.common = true;
        m.rect[1] = 0.0f;
        memset(m.clip, 0, sizeof m.clip);
        m.flags &= 0xFFFFu;
        m.image = 0;
        l.look = stir(bytes_of(l.look, &m, sizeof m), i->texture->id);
    } else if (i->kind == STROKES) {
        Stroke k = *(const Stroke *)i->at;
        if (k.info[0] != 0xFFFFFFFFu) { clipped_by(g, &l, k.info[0]); k.info[0] = 0; }
        l.pinned = true;
        l.look = bytes_of(l.look, &k, sizeof k);
    } else if (i->kind == TRIS) {
        Tri t = *(const Tri *)i->at;
        if (t.info[0] != 0xFFFFFFFFu) { clipped_by(g, &l, t.info[0] & 0xFFFFu); t.info[0] = 0; }
        l.pinned = true;
        l.look = bytes_of(l.look, &t, sizeof t);
    } else {
        Glyph t = *(const Glyph *)i->at;
        clipped_by(g, &l, t.clip_ix & 0xFFFFu);
        l.y = fine(t.pos[1]);
        l.common = true;
        t.pos[1] = 0.0f;
        l.look = stir(bytes_of(l.look, &t, 20), t.clip_ix >> 16);
        if (MAC) { l.look = blood_paint_texels(l.look, &t, i->texture, i->kind == ICONS); return l; }
        int w = (int)half(t.size[0]), rows = (int)half(t.size[1]);
        int ax = (int)lrintf(half(t.uv_pos[0]) * (float)g->atlas->w), ay = (int)lrintf(half(t.uv_pos[1]) * (float)g->atlas->h);
        if (ax >= 0 && ay >= 0 && w >= 0 && ax + w <= (int)g->atlas->w)
            for (int y = 0; y < rows && ay + y < (int)g->atlas->h; y++) l.look = bytes_of(l.look, g->atlas->data + (size_t)(ay + y) * g->atlas->w + ax, (size_t)w);
    }
    return l;
}

static void paint_box(const Page *g, const Item *items, const Look *looks, uint32_t count, V clear, Box b) {
    uint32_t back = store(clear), first = count;
    while (first > 0 && !(MAC && !looks) && !(looks[first - 1].solid && holds(looks[first - 1].plain, b.x0, b.y0, b.x1, b.y1))) first--;
    if (MAC && !looks) first = 0;
    else if (first > 0) first--;
    else for (int y = b.y0; y < b.y1; y++)
        for (int x = b.x0; x < b.x1; x++) g->px[(size_t)y * PITCH(g) + (size_t)x] = back;
    for (uint32_t n = first; n < count; n++) {
        const Item *i = &items[n];
        Box o = { i->x0 > b.x0 ? i->x0 : b.x0, i->y0 > b.y0 ? i->y0 : b.y0, i->x1 < b.x1 ? i->x1 : b.x1, i->y1 < b.y1 ? i->y1 : b.y1 };
        if (o.x0 >= o.x1 || o.y0 >= o.y1) continue;
        if (i->kind == QUADS || i->kind == HOLES) paint_quad(g, i->at, i->kind == HOLES || (MAC && ((const Quad *)i->at)->kind == 1u), o);
        else if (MAC && i->kind == GLYPHS) { Page own = *g; own.atlas = i->texture; paint_glyph(&own, i->at, o); }
        else if (i->kind == GLYPHS) paint_glyph(g, i->at, o);
        else if (i->kind == STROKES) paint_stroke(g, i->at, o);
        else if (i->kind == PICTURES) paint_picture(g, i->at, i->texture, o);
        else if (MAC) blood_paint_other(g, i, o);
        else paint_tri(g, i->at, o);
    }
}

static uint32_t across(uint32_t px) { return (px + TILE - 1) / TILE; }

static bool next_box(const uint64_t *was, const uint64_t *now, uint8_t *done, uint32_t w, uint32_t h, uint32_t *at, Box *out) {
    uint32_t cols = across(w), rows = across(h);
    for (; *at < cols * rows; (*at)++) {
        uint32_t i = *at, x = i % cols, y = i / cols, x1 = x, y1 = y + 1;
        if (done[i] || was[i] == now[i]) continue;
        done[i] = 1;
        x1++;
        while (x1 < cols && !done[y * cols + x1] && was[y * cols + x1] != now[y * cols + x1]) done[y * cols + x1++] = 1;
        for (; y1 < rows; y1++) {
            uint32_t n = x;
            while (n < x1 && !done[y1 * cols + n] && was[y1 * cols + n] != now[y1 * cols + n]) n++;
            if (n < x1) break;
            memset(done + y1 * cols + x, 1, x1 - x);
        }
        *out = (Box){ (int)(x * TILE), (int)(y * TILE), (int)(x1 * TILE < w ? x1 * TILE : w), (int)(y1 * TILE < h ? y1 * TILE : h) };
        return true;
    }
    return false;
}

static void name_tiles(const Look *looks, uint32_t count, uint64_t base, uint32_t w, uint32_t h, int moved, uint64_t *out) {
    int cols = (int)across(w), rows = (int)across(h);
    for (int i = 0; i < cols * rows; i++) out[i] = base;
    for (uint32_t n = 0; n < count; n++) {
        const Look *l = &looks[n];
        int top = l->box.y0 + moved, end = l->box.y1 + moved;
        for (int ty = top > 0 ? top / TILE : 0; ty < rows && ty * TILE < end; ty++) {
            int y0 = ty * TILE - moved, y1 = (ty * TILE + TILE < (int)h ? ty * TILE + TILE : (int)h) - moved;
            for (int tx = l->box.x0 / TILE; tx <= (l->box.x1 - 1) / TILE; tx++) {
                int x0 = tx * TILE, x1 = x0 + TILE < (int)w ? x0 + TILE : (int)w;
                uint64_t *t = &out[ty * cols + tx];
                if (holds(l->plain, x0, y0, x1, y1)) { *t = stir(l->solid ? base : *t, l->fill); continue; }
                uint64_t v = stir(stir(*t, l->look), (uint32_t)(l->y - y0 * 256));
                if (l->pinned) v = stir(v, (uint32_t)y0);
                Area seen = overlap(l->full, (Area){ (int16_t)x0, (int16_t)y0, (int16_t)x1, (int16_t)y1 });
                if (!holds(l->open, seen.x0, seen.y0, seen.x1, seen.y1)) v = stir(stir(v, l->clip), (uint32_t)(l->clip_y - y0 * 256));
                *t = v;
            }
        }
    }
}

enum { NAMES = 1024, VOTES = 8 };
static int shift_since(const Past *was, const Look *now, uint32_t count) {
    struct { uint64_t look; int32_t y; bool twice; } *known = calloc(NAMES, sizeof *known);
    if (!known) return 0;
    uint32_t kept = 0;
    for (uint32_t n = 0; n < was->count && kept < NAMES * 3 / 4; n++) {
        if (!was->at[n].common) continue;
        uint32_t at = (uint32_t)was->at[n].look % NAMES;
        while (known[at].look && known[at].look != was->at[n].look) at = (at + 1) % NAMES;
        if (known[at].look) known[at].twice = true;
        else { known[at].look = was->at[n].look; known[at].y = was->at[n].y; kept++; }
    }
    struct { int32_t by; uint32_t votes; } vote[VOTES] = { 0 };
    for (uint32_t n = 0; n < count; n++) {
        if (!now[n].common) continue;
        uint32_t at = (uint32_t)now[n].look % NAMES;
        while (known[at].look && known[at].look != now[n].look) at = (at + 1) % NAMES;
        if (!known[at].look || known[at].twice) continue;
        int32_t by = now[n].y - known[at].y, whole_px = (by + (by < 0 ? -128 : 128)) / 256;
        if (whole_px == 0 || abs(by - whole_px * 256) > 4) continue;
        int k = 0;
        while (k < VOTES && vote[k].votes && vote[k].by != whole_px) k++;
        if (k < VOTES) { vote[k].by = whole_px; vote[k].votes++; }
    }
    free(known);
    int best = 0;
    for (int k = 1; k < VOTES; k++) if (vote[k].votes > vote[best].votes) best = k;
    return vote[best].votes ? vote[best].by : 0;
}

static void slide(const Page *g, const uint64_t *was, const uint64_t *now, const uint64_t *old, int by, uint8_t *done) {
    int cols = (int)across(g->w), rows = (int)across(g->h), h = (int)g->h;
    for (int i = 0; i < rows; i++) {
        int ty = by > 0 ? rows - 1 - i : i, y0 = ty * TILE, y1 = y0 + TILE < h ? y0 + TILE : h;
        if (y0 - by < 0 || y1 - by > h) continue;
        for (int tx = 0; tx < cols; tx++) {
            int k = ty * cols + tx;
            done[k] = was[k] != now[k] && old[k] == now[k];
        }
        for (int n = 0; n < y1 - y0; n++) {
            int y = by > 0 ? y1 - 1 - n : y0 + n;
            for (int tx = 0; tx < cols; tx++) {
                int from = tx;
                while (tx < cols && done[ty * cols + tx]) tx++;
                if (tx == from) continue;
                int x1 = tx * TILE < (int)g->w ? tx * TILE : (int)g->w;
                memcpy(g->px + (size_t)y * PITCH(g) + from * TILE, g->px + (size_t)(y - by) * PITCH(g) + from * TILE, (size_t)(x1 - from * TILE) * 4);
            }
        }
    }
}
