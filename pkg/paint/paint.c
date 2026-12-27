#define _GNU_SOURCE
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <webgpu/webgpu.h>
#include <webgpu/wgpu.h>
#include <xcb/xcb.h>
#include "brush.h"

enum { FRAMES = 3, SIDE = 16384 };

typedef struct Shm { struct wl_buffer *wl; uint32_t *px; size_t bytes; uint32_t w, h; bool busy, dead; uint64_t used, *seen; Past past; } Shm;

struct WGPUBufferImpl { int refs; uint64_t size; uint8_t *data; };
struct WGPUTextureViewImpl { WGPUTexture texture; };
struct WGPUBindGroupImpl { int refs; WGPUBuffer buffer[9]; WGPUTexture texture; };
struct WGPURenderPipelineImpl { enum Kind kind; };
typedef struct { enum Kind kind; uint32_t first, count; WGPUTexture texture; } Draw;
struct WGPURenderPassEncoderImpl { WGPUTexture into; V clear; enum Kind kind; WGPUBindGroup frame, picture; Draw *draws; uint32_t count, room; };
struct WGPUSurfaceImpl {
    struct wl_display *display;
    struct wl_surface *surface;
    struct wl_event_queue *queue;
    struct wl_shm *shm;
    xcb_connection_t *xcb;
    uint32_t window, gc;
    uint8_t depth;
    uint32_t w, h;
    bool clear;
    Shm *frames[FRAMES];
    WGPUTexture current;
    uint64_t *shown, turn;
    WGPUSurface next;
};
static WGPUSurface surfaces;

void (*blood_paint_shown)(const uint32_t *px, uint32_t width, uint32_t height);

static int nothing;

static void paint(WGPURenderPassEncoder r) {
    static __thread Item *items;
    static __thread uint32_t room;
    static __thread Past fresh;
    WGPUTexture t = r->into;
    const Uniforms *u = (const void *)r->frame->buffer[0]->data;
    Page g = { .px = (void *)t->data, .w = t->w, .h = t->h, .scale = u->scale, .aa = 0.5f / maxf(u->scale, 1.0f), .clips = (const void *)r->frame->buffer[3]->data,
               .clip_count = (uint32_t)(r->frame->buffer[3]->size / sizeof(Clip)), .atlas = r->frame->texture };
    g.sx = (float)t->w / maxf(u->viewport[0], 1.0f);
    g.sy = (float)t->h / maxf(u->viewport[1], 1.0f);
    g.ux = 1.0f / g.sx;
    g.uy = 1.0f / g.sy;
    static const struct { int buffer; size_t size; } FROM[] = { { 1, sizeof(Quad) }, { 1, sizeof(Quad) }, { 2, sizeof(Glyph) }, { 4, sizeof(Stroke) }, { 5, sizeof(Photo) }, { 8, sizeof(Tri) } };
    uint32_t tiles = across(t->w) * across(t->h), count = 0, need = 0, at = 0, changed = 0;
    for (uint32_t d = 0; d < r->count; d++) need += r->draws[d].count;
    if (need > room) {
        Item *more = realloc(items, (need + 256) * sizeof *items);
        if (!more) return;
        items = more;
        room = need + 256;
    }
    if (need > fresh.room) {
        Look *more = realloc(fresh.at, (need + 256) * sizeof *more);
        if (!more) return;
        fresh.at = more;
        fresh.room = need + 256;
    }
    uint64_t *now = malloc(tiles * 2 * sizeof *now), *old = now + tiles;
    uint8_t *done = calloc(tiles, 1);
    if (!now || !done) { free(now); free(done); return; }
    uint64_t base = bytes_of(bytes_of(7, &r->clear, sizeof r->clear), u, 12);
    for (uint32_t d = 0; d < r->count; d++) {
        Draw *w = &r->draws[d];
        const uint8_t *list = r->frame->buffer[FROM[w->kind].buffer]->data;
        for (uint32_t i = 0; i < w->count; i++) {
            Item *o = &items[count];
            *o = (Item){ .kind = w->kind, .at = list + (size_t)(w->first + i) * FROM[w->kind].size, .texture = w->texture };
            if (place(&g, o)) fresh.at[count++] = look_of(&g, o);
        }
    }
    fresh.count = count;
    name_tiles(fresh.at, count, base, t->w, t->h, 0, now);
    if (!t->drawn) for (uint32_t i = 0; i < tiles; i++) t->seen[i] = ~now[i];
    for (uint32_t i = 0; i < tiles; i++) changed += t->seen[i] != now[i];
    int by = t->drawn && changed > 8 ? shift_since(t->past, fresh.at, count) : 0;
    if (by) {
        name_tiles(t->past->at, t->past->count, base, t->w, t->h, by, old);
        slide(&g, t->seen, now, old, by, done);
    }
    for (Box b; next_box(t->seen, now, done, t->w, t->h, &at, &b);) paint_box(&g, items, fresh.at, count, r->clear, b);
    memcpy(t->seen, now, tiles * sizeof *now);
    t->drawn = true;
    Past was = *t->past;
    *t->past = fresh;
    fresh = was;
    free(now);
    free(done);
}

static void let_go(Shm *f) {
    if (!f) return;
    if (f->wl) wl_buffer_destroy(f->wl);
    if (f->px) munmap(f->px, f->bytes);
    free(f->seen);
    free(f->past.at);
    free(f);
}
static void on_release(void *data, struct wl_buffer *wl) {
    (void)wl;
    Shm *f = data;
    f->busy = false;
    if (f->dead) let_go(f);
}
static const struct wl_buffer_listener RELEASE = { .release = on_release };

static Shm *new_frame(WGPUSurface s) {
    Shm *f = calloc(1, sizeof *f);
    if (!f) return NULL;
    f->w = s->w;
    f->h = s->h;
    f->bytes = (size_t)s->w * s->h * 4;
    f->seen = calloc(across(s->w) * across(s->h), sizeof *f->seen);
    int fd = s->xcb ? -1 : memfd_create("bramley-window", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (!s->xcb && (fd < 0 || ftruncate(fd, (off_t)f->bytes) != 0)) { if (fd >= 0) close(fd); let_go(f); return NULL; }
    if (fd >= 0) fcntl(fd, F_ADD_SEALS, F_SEAL_SHRINK);
    f->px = mmap(NULL, f->bytes, PROT_READ | PROT_WRITE, fd < 0 ? MAP_PRIVATE | MAP_ANONYMOUS : MAP_SHARED, fd, 0);
    if (f->px == MAP_FAILED) f->px = NULL;
    if (fd >= 0 && f->px) {
        struct wl_shm_pool *pool = wl_shm_create_pool(s->shm, fd, (int32_t)f->bytes);
        f->wl = wl_shm_pool_create_buffer(pool, 0, (int32_t)f->w, (int32_t)f->h, (int32_t)f->w * 4, s->clear ? WL_SHM_FORMAT_ARGB8888 : WL_SHM_FORMAT_XRGB8888);
        wl_shm_pool_destroy(pool);
        wl_buffer_add_listener(f->wl, &RELEASE, f);
    }
    if (fd >= 0) close(fd);
    if (!f->px || !f->seen || (!s->xcb && !f->wl)) { let_go(f); return NULL; }
    return f;
}
static void drop_frame(WGPUSurface s, int i) {
    Shm *f = s->frames[i];
    s->frames[i] = NULL;
    if (!f) return;
    if (f->busy) f->dead = true;
    else let_go(f);
}

static void on_global(void *data, struct wl_registry *r, uint32_t name, const char *what, uint32_t version) {
    (void)version;
    WGPUSurface s = data;
    if (strcmp(what, wl_shm_interface.name) == 0 && !s->shm) s->shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
}
static void on_gone(void *data, struct wl_registry *r, uint32_t name) { (void)data; (void)r; (void)name; }
static const struct wl_registry_listener GLOBALS = { .global = on_global, .global_remove = on_gone };

static bool find_shm(WGPUSurface s) {
    s->queue = wl_display_create_queue(s->display);
    struct wl_display *mine = s->queue ? wl_proxy_create_wrapper(s->display) : NULL;
    if (!mine) return false;
    wl_proxy_set_queue((struct wl_proxy *)mine, s->queue);
    struct wl_registry *r = wl_display_get_registry(mine);
    wl_proxy_wrapper_destroy(mine);
    if (!r) return false;
    wl_registry_add_listener(r, &GLOBALS, s);
    wl_display_roundtrip_queue(s->display, s->queue);
    wl_registry_destroy(r);
    return s->shm != NULL;
}

WGPUSurface wgpuInstanceCreateSurface(WGPUInstance instance, WGPUSurfaceDescriptor const *d) {
    (void)instance;
    WGPUSurface s = calloc(1, sizeof *s);
    if (!s || !d->nextInChain) { free(s); return NULL; }
    if (d->nextInChain->sType == WGPUSType_SurfaceSourceWaylandSurface) {
        const WGPUSurfaceSourceWaylandSurface *w = (const void *)d->nextInChain;
        s->display = w->display;
        s->surface = w->surface;
        if (find_shm(s)) { s->next = surfaces; surfaces = s; return s; }
    } else if (d->nextInChain->sType == WGPUSType_SurfaceSourceXCBWindow) {
        const WGPUSurfaceSourceXCBWindow *x = (const void *)d->nextInChain;
        s->xcb = x->connection;
        s->window = x->window;
        xcb_get_geometry_reply_t *g = xcb_get_geometry_reply(s->xcb, xcb_get_geometry(s->xcb, s->window), NULL);
        if (g) {
            s->depth = g->depth;
            free(g);
            s->gc = xcb_generate_id(s->xcb);
            uint32_t quiet = 0;
            xcb_create_gc(s->xcb, s->gc, s->window, XCB_GC_GRAPHICS_EXPOSURES, &quiet);
            return s;
        }
    }
    wgpuSurfaceRelease(s);
    return NULL;
}
void blood_paint_settle(void) {
    for (WGPUSurface s = surfaces; s; s = s->next) {
        wl_display_dispatch_queue_pending(s->display, s->queue);
        for (int i = 0; i < FRAMES; i++)
            if (s->frames[i] && !s->frames[i]->busy && s->frames[i]->used != s->turn) drop_frame(s, i);
    }
}
void wgpuSurfaceRelease(WGPUSurface s) {
    if (!s) return;
    for (WGPUSurface *at = &surfaces; *at; at = &(*at)->next) if (*at == s) { *at = s->next; break; }
    if (s->queue && s->display) wl_display_dispatch_queue_pending(s->display, s->queue);
    if (s->current) wgpuTextureRelease(s->current);
    for (int i = 0; i < FRAMES; i++) let_go(s->frames[i]);
    if (s->shm) wl_shm_destroy(s->shm);
    if (s->queue) wl_event_queue_destroy(s->queue);
    if (s->xcb && s->gc) xcb_free_gc(s->xcb, s->gc);
    free(s->shown);
    free(s);
}
WGPUStatus wgpuSurfaceGetCapabilities(WGPUSurface s, WGPUAdapter adapter, WGPUSurfaceCapabilities *c) {
    (void)adapter;
    static const WGPUTextureFormat FORMAT[] = { WGPUTextureFormat_BGRA8UnormSrgb };
    static const WGPUCompositeAlphaMode ALPHA[] = { WGPUCompositeAlphaMode_Opaque, WGPUCompositeAlphaMode_Premultiplied };
    c->formatCount = 1;
    c->formats = FORMAT;
    c->alphaModeCount = s->xcb && s->depth != 32 ? 1 : 2;
    c->alphaModes = ALPHA;
    return WGPUStatus_Success;
}
void wgpuSurfaceCapabilitiesFreeMembers(WGPUSurfaceCapabilities c) { (void)c; }
void wgpuSurfaceConfigure(WGPUSurface s, WGPUSurfaceConfiguration const *c) {
    bool clear = c->alphaMode == WGPUCompositeAlphaMode_Premultiplied;
    if (s->w == c->width && s->h == c->height && s->clear == clear) return;
    for (int i = 0; i < FRAMES; i++) drop_frame(s, i);
    s->w = c->width;
    s->h = c->height;
    s->clear = clear;
    free(s->shown);
    s->shown = NULL;
}
void wgpuSurfaceUnconfigure(WGPUSurface s) {
    for (int i = 0; i < FRAMES; i++) drop_frame(s, i);
    s->w = s->h = 0;
}

static Shm *free_frame(WGPUSurface s) {
    Shm *best = NULL;
    for (int i = 0; i < FRAMES; i++)
        if (s->frames[i] && !s->frames[i]->busy && (!best || s->frames[i]->used > best->used)) best = s->frames[i];
    if (best) return best;
    for (int i = 0; i < FRAMES; i++)
        if (!s->frames[i]) return s->frames[i] = new_frame(s);
    return NULL;
}
void wgpuSurfaceGetCurrentTexture(WGPUSurface s, WGPUSurfaceTexture *out) {
    out->texture = NULL;
    out->status = WGPUSurfaceGetCurrentTextureStatus_Timeout;
    if (!s->w || !s->h) return;
    if (s->queue) wl_display_dispatch_queue_pending(s->display, s->queue);
    Shm *f = free_frame(s);
    if (!f && s->queue) {
        wl_display_roundtrip_queue(s->display, s->queue);
        f = free_frame(s);
    }
    WGPUTexture t = f ? calloc(1, sizeof *t) : NULL;
    if (!t) return;
    *t = (struct WGPUTextureImpl){ .refs = 2, .w = f->w, .h = f->h, .bytes = 4, .data = (void *)f->px, .seen = f->seen, .past = &f->past, .shm = f, .drawn = f->used != 0 };
    if (s->current) wgpuTextureRelease(s->current);
    s->current = t;
    out->texture = t;
    out->status = WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal;
}

static void send_rows(WGPUSurface s, const Shm *f) {
    uint64_t most = (uint64_t)xcb_get_maximum_request_length(s->xcb) * 4 - 64;
    uint32_t step = (uint32_t)(most / (f->w * 4));
    if (step == 0) return;
    for (uint32_t y = 0; y < f->h; y += step) {
        uint32_t rows = f->h - y < step ? f->h - y : step;
        xcb_put_image(s->xcb, XCB_IMAGE_FORMAT_Z_PIXMAP, s->window, s->gc, (uint16_t)f->w, (uint16_t)rows, 0, (int16_t)y, 0, s->depth, rows * f->w * 4, (const uint8_t *)(f->px + (size_t)y * f->w));
    }
    xcb_flush(s->xcb);
}
WGPUStatus wgpuSurfacePresent(WGPUSurface s) {
    WGPUTexture t = s->current;
    if (!t || !t->shm || !t->drawn) return WGPUStatus_Error;
    Shm *f = t->shm;
    uint32_t tiles = across(f->w) * across(f->h), at = 0;
    f->used = ++s->turn;
    if (blood_paint_shown) blood_paint_shown(f->px, f->w, f->h);
    if (s->xcb) send_rows(s, f);
    else {
        uint8_t *done = calloc(tiles, 1);
        bool whole_window = !s->shown || !done;
        if (!s->shown) s->shown = calloc(tiles, sizeof *s->shown);
        wl_surface_attach(s->surface, f->wl, 0, 0);
        bool exact = wl_proxy_get_version((struct wl_proxy *)s->surface) >= WL_SURFACE_DAMAGE_BUFFER_SINCE_VERSION;
        if (whole_window || !exact) wl_surface_damage(s->surface, 0, 0, INT32_MAX, INT32_MAX);
        else for (Box b; next_box(s->shown, f->seen, done, f->w, f->h, &at, &b);) wl_surface_damage_buffer(s->surface, b.x0, b.y0, b.x1 - b.x0, b.y1 - b.y0);
        if (s->shown) memcpy(s->shown, f->seen, tiles * sizeof *s->shown);
        free(done);
        f->busy = true;
        wl_surface_commit(s->surface);
        wl_display_flush(s->display);
        for (int i = 0; i < FRAMES; i++)
            if (s->frames[i] && s->frames[i] != f && !s->frames[i]->busy && s->turn - s->frames[i]->used > 30) drop_frame(s, i);
    }
    s->current = NULL;
    wgpuTextureRelease(t);
    return WGPUStatus_Success;
}

static uint64_t next_id;
WGPUTexture wgpuDeviceCreateTexture(WGPUDevice d, WGPUTextureDescriptor const *w) {
    (void)d;
    WGPUTexture t = calloc(1, sizeof *t);
    if (!t) return NULL;
    t->refs = 1;
    t->w = w->size.width;
    t->h = w->size.height;
    t->bytes = w->format == WGPUTextureFormat_R8Unorm ? 1 : 4;
    t->id = __atomic_add_fetch(&next_id, 1, __ATOMIC_RELAXED);
    bool into = w->usage & WGPUTextureUsage_RenderAttachment;
    if (!into && t->bytes == 4) return t;
    t->data = calloc((size_t)t->w * t->h, (size_t)t->bytes);
    if (into) {
        t->seen = calloc(across(t->w) * across(t->h), sizeof *t->seen);
        t->past = calloc(1, sizeof *t->past);
    }
    if (t->data && ((t->seen && t->past) || !into)) return t;
    wgpuTextureRelease(t);
    return NULL;
}
void wgpuTextureRelease(WGPUTexture t) {
    if (!t || --t->refs > 0) return;
    if (!t->shm) {
        if (t->past) free(t->past->at);
        free(t->data);
        free(t->seen);
        free(t->past);
    }
    free(t);
}
WGPUTextureView wgpuTextureCreateView(WGPUTexture t, WGPUTextureViewDescriptor const *d) {
    (void)d;
    WGPUTextureView v = calloc(1, sizeof *v);
    if (!v) return NULL;
    v->texture = t;
    t->refs++;
    return v;
}
void wgpuTextureViewRelease(WGPUTextureView v) {
    if (!v) return;
    wgpuTextureRelease(v->texture);
    free(v);
}
static bool opaque(const uint8_t *from, uint32_t w, uint32_t h, size_t stride) {
    for (uint32_t y = 0; y < h; y++)
        for (uint32_t x = 0; x < w; x++) if (from[y * stride + x * 4 + 3] != 255) return false;
    return true;
}
static void packed_in(WGPUTexture t, const uint8_t *from, size_t stride) {
    uint8_t *to = malloc((size_t)t->w * t->h * 3);
    if (!to) return;
    free(t->data);
    t->data = to;
    t->bytes = 3;
    for (uint32_t y = 0; y < t->h; y++)
        for (uint32_t x = 0; x < t->w; x++, to += 3) memcpy(to, from + y * stride + x * 4, 3);
}
static void rows_in(WGPUTexture t, uint32_t x, uint32_t y, uint32_t w, uint32_t h, const uint8_t *from, size_t stride) {
    if (x > t->w || w > t->w - x || y > t->h || h > t->h - y) return;
    if (t->bytes != 1 && !t->seen) {
        if (w == t->w && h == t->h) {
            free(t->data);
            t->data = NULL;
            t->bytes = 4;
            if (opaque(from, w, h, stride)) { packed_in(t, from, stride); return; }
        }
        if (!t->data) t->data = calloc((size_t)t->w * t->h, 4);
        if (!t->data || t->bytes == 3) return;
    }
    for (uint32_t r = 0; r < h; r++) memcpy(t->data + ((size_t)(y + r) * t->w + x) * (size_t)t->bytes, from + r * stride, (size_t)w * (size_t)t->bytes);
}
void wgpuQueueWriteTexture(WGPUQueue q, WGPUTexelCopyTextureInfo const *to, void const *data, size_t n, WGPUTexelCopyBufferLayout const *l, WGPUExtent3D const *e) {
    (void)q;
    (void)n;
    rows_in(to->texture, to->origin.x, to->origin.y, e->width, e->height, (const uint8_t *)data + l->offset, l->bytesPerRow);
}
void wgpuCommandEncoderCopyBufferToTexture(WGPUCommandEncoder c, WGPUTexelCopyBufferInfo const *from, WGPUTexelCopyTextureInfo const *to, WGPUExtent3D const *e) {
    (void)c;
    rows_in(to->texture, to->origin.x, to->origin.y, e->width, e->height, from->buffer->data + from->layout.offset, from->layout.bytesPerRow);
}
void wgpuCommandEncoderCopyTextureToBuffer(WGPUCommandEncoder c, WGPUTexelCopyTextureInfo const *from, WGPUTexelCopyBufferInfo const *to, WGPUExtent3D const *e) {
    (void)c;
    WGPUTexture t = from->texture;
    for (uint32_t r = 0; r < e->height; r++)
        memcpy(to->buffer->data + to->layout.offset + (size_t)r * to->layout.bytesPerRow, t->data + ((size_t)(from->origin.y + r) * t->w + from->origin.x) * (size_t)t->bytes, (size_t)e->width * (size_t)t->bytes);
}

WGPUBuffer wgpuDeviceCreateBuffer(WGPUDevice d, WGPUBufferDescriptor const *w) {
    (void)d;
    WGPUBuffer b = calloc(1, sizeof *b);
    if (!b) return NULL;
    *b = (struct WGPUBufferImpl){ 1, w->size, calloc(1, w->size ? w->size : 1) };
    if (b->data) return b;
    free(b);
    return NULL;
}
uint64_t wgpuBufferGetSize(WGPUBuffer b) { return b->size; }
void *wgpuBufferGetMappedRange(WGPUBuffer b, size_t at, size_t n) { return at + n <= b->size ? b->data + at : NULL; }
void const *wgpuBufferGetConstMappedRange(WGPUBuffer b, size_t at, size_t n) { return wgpuBufferGetMappedRange(b, at, n); }
void wgpuBufferUnmap(WGPUBuffer b) { (void)b; }
void wgpuBufferRelease(WGPUBuffer b) {
    if (!b || --b->refs > 0) return;
    free(b->data);
    free(b);
}
WGPUFuture wgpuBufferMapAsync(WGPUBuffer b, WGPUMapMode m, size_t at, size_t n, WGPUBufferMapCallbackInfo c) {
    (void)b;
    (void)m;
    (void)at;
    (void)n;
    c.callback(WGPUMapAsyncStatus_Success, (WGPUStringView){ 0 }, c.userdata1, c.userdata2);
    return (WGPUFuture){ 0 };
}
void wgpuQueueWriteBuffer(WGPUQueue q, WGPUBuffer b, uint64_t at, void const *data, size_t n) {
    (void)q;
    if (at <= b->size && n <= b->size - at) memcpy(b->data + at, data, n);
}
void wgpuCommandEncoderCopyBufferToBuffer(WGPUCommandEncoder c, WGPUBuffer from, uint64_t at, WGPUBuffer to, uint64_t into, uint64_t n) {
    (void)c;
    if (at + n <= from->size && into + n <= to->size) memcpy(to->data + into, from->data + at, n);
}

WGPUBindGroup wgpuDeviceCreateBindGroup(WGPUDevice d, WGPUBindGroupDescriptor const *w) {
    (void)d;
    WGPUBindGroup g = calloc(1, sizeof *g);
    if (!g) return NULL;
    g->refs = 1;
    for (size_t i = 0; i < w->entryCount; i++) {
        const WGPUBindGroupEntry *e = &w->entries[i];
        if (e->buffer && e->binding < 9) { g->buffer[e->binding] = e->buffer; e->buffer->refs++; }
        if (e->textureView) { g->texture = e->textureView->texture; g->texture->refs++; }
    }
    return g;
}
void wgpuBindGroupRelease(WGPUBindGroup g) {
    if (!g || --g->refs > 0) return;
    for (int i = 0; i < 9; i++) wgpuBufferRelease(g->buffer[i]);
    wgpuTextureRelease(g->texture);
    free(g);
}

WGPURenderPipeline wgpuDeviceCreateRenderPipeline(WGPUDevice d, WGPURenderPipelineDescriptor const *w) {
    (void)d;
    static const struct { const char *name; enum Kind kind; } KNOWN[] = { { "quad_fs", QUADS }, { "vibrancy_fs", HOLES }, { "glyph_fs", GLYPHS }, { "stroke_fs", STROKES }, { "image_fs", PICTURES }, { "tri_fs", TRIS } };
    WGPUStringView name = w->fragment->entryPoint;
    size_t n = name.length == WGPU_STRLEN ? strlen(name.data) : name.length;
    for (size_t i = 0; i < sizeof KNOWN / sizeof *KNOWN; i++)
        if (strlen(KNOWN[i].name) == n && memcmp(KNOWN[i].name, name.data, n) == 0) {
            WGPURenderPipeline p = calloc(1, sizeof *p);
            if (p) p->kind = KNOWN[i].kind;
            return p;
        }
    return NULL;
}
void wgpuRenderPipelineRelease(WGPURenderPipeline p) { free(p); }

WGPURenderPassEncoder wgpuCommandEncoderBeginRenderPass(WGPUCommandEncoder c, WGPURenderPassDescriptor const *d) {
    (void)c;
    WGPURenderPassEncoder r = calloc(1, sizeof *r);
    if (!r) return NULL;
    WGPUColor k = d->colorAttachments[0].clearValue;
    r->into = d->colorAttachments[0].view->texture;
    r->clear = (V){ (float)k.r, (float)k.g, (float)k.b, (float)k.a };
    return r;
}
void wgpuRenderPassEncoderSetPipeline(WGPURenderPassEncoder r, WGPURenderPipeline p) { r->kind = p->kind; }
void wgpuRenderPassEncoderSetBindGroup(WGPURenderPassEncoder r, uint32_t at, WGPUBindGroup g, size_t n, uint32_t const *offsets) {
    (void)n;
    (void)offsets;
    if (at == 0) r->frame = g;
    else r->picture = g;
}
void wgpuRenderPassEncoderDraw(WGPURenderPassEncoder r, uint32_t vertices, uint32_t count, uint32_t first_vertex, uint32_t first) {
    (void)vertices;
    (void)first_vertex;
    if (r->count == r->room) {
        Draw *more = realloc(r->draws, (r->room + 64) * sizeof *more);
        if (!more) return;
        r->draws = more;
        r->room += 64;
    }
    r->draws[r->count++] = (Draw){ r->kind, first, count, r->kind == PICTURES && r->picture ? r->picture->texture : NULL };
}
void wgpuRenderPassEncoderEnd(WGPURenderPassEncoder r) { if (r->frame && r->into->seen) paint(r); }
void wgpuRenderPassEncoderRelease(WGPURenderPassEncoder r) {
    free(r->draws);
    free(r);
}

#define SAME(type) ((type)(void *)&nothing)
WGPUInstance wgpuCreateInstance(WGPUInstanceDescriptor const *d) { (void)d; return SAME(WGPUInstance); }
void wgpuInstanceRelease(WGPUInstance i) { (void)i; }
void wgpuInstanceProcessEvents(WGPUInstance i) { (void)i; }
WGPUFuture wgpuInstanceRequestAdapter(WGPUInstance i, WGPURequestAdapterOptions const *o, WGPURequestAdapterCallbackInfo c) {
    (void)i;
    (void)o;
    c.callback(WGPURequestAdapterStatus_Success, SAME(WGPUAdapter), (WGPUStringView){ 0 }, c.userdata1, c.userdata2);
    return (WGPUFuture){ 0 };
}
static WGPUStatus limits(WGPULimits *l) {
    l->maxTextureDimension2D = SIDE;
    l->maxBufferSize = 1ull << 30;
    l->maxStorageBufferBindingSize = 1ull << 30;
    return WGPUStatus_Success;
}
WGPUStatus wgpuAdapterGetLimits(WGPUAdapter a, WGPULimits *l) { (void)a; return limits(l); }
WGPUStatus wgpuDeviceGetLimits(WGPUDevice d, WGPULimits *l) { (void)d; return limits(l); }
void wgpuAdapterRelease(WGPUAdapter a) { (void)a; }
WGPUFuture wgpuAdapterRequestDevice(WGPUAdapter a, WGPUDeviceDescriptor const *d, WGPURequestDeviceCallbackInfo c) {
    (void)a;
    (void)d;
    c.callback(WGPURequestDeviceStatus_Success, SAME(WGPUDevice), (WGPUStringView){ 0 }, c.userdata1, c.userdata2);
    return (WGPUFuture){ 0 };
}
WGPUQueue wgpuDeviceGetQueue(WGPUDevice d) { (void)d; return SAME(WGPUQueue); }
WGPUBool wgpuDevicePoll(WGPUDevice d, WGPUBool wait, WGPUSubmissionIndex const *at) { (void)d; (void)wait; (void)at; return true; }
void wgpuDeviceRelease(WGPUDevice d) { (void)d; }
void wgpuDevicePushErrorScope(WGPUDevice d, WGPUErrorFilter f) { (void)d; (void)f; }
WGPUFuture wgpuDevicePopErrorScope(WGPUDevice d, WGPUPopErrorScopeCallbackInfo c) {
    (void)d;
    c.callback(WGPUPopErrorScopeStatus_Success, WGPUErrorType_NoError, (WGPUStringView){ 0 }, c.userdata1, c.userdata2);
    return (WGPUFuture){ 0 };
}
void wgpuQueueRelease(WGPUQueue q) { (void)q; }
void wgpuQueueSubmit(WGPUQueue q, size_t n, WGPUCommandBuffer const *c) { (void)q; (void)n; (void)c; }
WGPUCommandEncoder wgpuDeviceCreateCommandEncoder(WGPUDevice d, WGPUCommandEncoderDescriptor const *w) { (void)d; (void)w; return SAME(WGPUCommandEncoder); }
WGPUCommandBuffer wgpuCommandEncoderFinish(WGPUCommandEncoder c, WGPUCommandBufferDescriptor const *d) { (void)c; (void)d; return SAME(WGPUCommandBuffer); }
void wgpuCommandEncoderRelease(WGPUCommandEncoder c) { (void)c; }
void wgpuCommandBufferRelease(WGPUCommandBuffer c) { (void)c; }
WGPUSampler wgpuDeviceCreateSampler(WGPUDevice d, WGPUSamplerDescriptor const *w) { (void)d; (void)w; return SAME(WGPUSampler); }
void wgpuSamplerRelease(WGPUSampler s) { (void)s; }
WGPUShaderModule wgpuDeviceCreateShaderModule(WGPUDevice d, WGPUShaderModuleDescriptor const *w) { (void)d; (void)w; return SAME(WGPUShaderModule); }
void wgpuShaderModuleRelease(WGPUShaderModule m) { (void)m; }
WGPUPipelineLayout wgpuDeviceCreatePipelineLayout(WGPUDevice d, WGPUPipelineLayoutDescriptor const *w) { (void)d; (void)w; return SAME(WGPUPipelineLayout); }
void wgpuPipelineLayoutRelease(WGPUPipelineLayout l) { (void)l; }
WGPUBindGroupLayout wgpuDeviceCreateBindGroupLayout(WGPUDevice d, WGPUBindGroupLayoutDescriptor const *w) { (void)d; (void)w; return SAME(WGPUBindGroupLayout); }
void wgpuBindGroupLayoutRelease(WGPUBindGroupLayout l) { (void)l; }
