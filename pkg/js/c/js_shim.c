#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "quickjs.h"

typedef struct Frame Frame;
typedef int32_t HostFn(Frame *f);

typedef struct { JSValue promise, reason; } Rejection;
typedef struct { HostFn *fn; char *name; } Host;

typedef struct Engine {
    JSRuntime *rt;
    JSContext *ctx;
    uint64_t state;
    int depth;
    Host *hosts;
    int host_count;
    Rejection *rejections;
    size_t rejection_count;
} Engine;

struct Frame {
    Engine *e;
    const char *text;
    const char *name;
    int count;
    JSValue slots[];
};

static void on_rejection(JSContext *ctx, JSValueConst promise, JSValueConst reason, bool handled, void *opaque) {
    Engine *e = opaque;
    if (handled) {
        for (size_t i = 0; i < e->rejection_count; i++) {
            Rejection r = e->rejections[i];
            if (JS_VALUE_GET_PTR(r.promise) != JS_VALUE_GET_PTR(promise)) continue;
            e->rejections[i] = e->rejections[--e->rejection_count];
            JS_FreeValue(ctx, r.promise);
            JS_FreeValue(ctx, r.reason);
            return;
        }
        return;
    }
    Rejection *grown = realloc(e->rejections, (e->rejection_count + 1) * sizeof *grown);
    if (!grown) abort();
    e->rejections = grown;
    grown[e->rejection_count++] = (Rejection){ JS_DupValue(ctx, promise), JS_DupValue(ctx, reason) };
}

Engine *bjs_engine_new(size_t max_stack, uint64_t state) {
    Engine *e = calloc(1, sizeof *e);
    if (!e) return NULL;
    e->state = state;
    e->rt = JS_NewRuntime();
    e->ctx = e->rt ? JS_NewContext(e->rt) : NULL;
    if (!e->ctx) {
        if (e->rt) JS_FreeRuntime(e->rt);
        free(e);
        return NULL;
    }
    JS_SetContextOpaque(e->ctx, e);
    JS_SetMaxStackSize(e->rt, max_stack);
    JS_SetHostPromiseRejectionTracker(e->rt, on_rejection, e);
    return e;
}

void bjs_rejections_clear(Engine *e) {
    Rejection *held = e->rejections;
    size_t n = e->rejection_count;
    e->rejections = NULL;
    e->rejection_count = 0;
    for (size_t i = 0; i < n; i++) {
        JS_FreeValue(e->ctx, held[i].promise);
        JS_FreeValue(e->ctx, held[i].reason);
    }
    free(held);
}

void bjs_engine_free(Engine *e) {
    JS_SetHostPromiseRejectionTracker(e->rt, NULL, NULL);
    bjs_rejections_clear(e);
    JS_FreeContext(e->ctx);
    JS_FreeRuntime(e->rt);
    for (int i = 0; i < e->host_count; i++) free(e->hosts[i].name);
    free(e->hosts);
    free(e);
}

Frame *bjs_frame_new(Engine *e, uint32_t count) {
    Frame *f = calloc(1, sizeof *f + count * sizeof(JSValue));
    if (!f) abort();
    f->e = e;
    f->count = (int)count;
    for (uint32_t i = 0; i < count; i++) f->slots[i] = JS_UNDEFINED;
    return f;
}

void bjs_frame_free(Frame *f) {
    if (f->text) JS_FreeCString(f->e->ctx, f->text);
    for (int i = 0; i < f->count; i++) JS_FreeValue(f->e->ctx, f->slots[i]);
    free(f);
}

uint32_t bjs_frame_count(Frame *f) { return (uint32_t)f->count; }
uint64_t bjs_frame_state(Frame *f) { return f->e->state; }

const char *bjs_frame_name(Frame *f) { return f->name ? f->name : ""; }

static JSValue *slot(Frame *f, uint32_t i) {
    if (i >= (uint32_t)f->count) abort();
    return &f->slots[i];
}

static int32_t put(Frame *f, uint32_t i, JSValue v) {
    int32_t rc = 0;
    if (JS_IsException(v)) {
        v = JS_GetException(f->e->ctx);
        rc = -1;
    }
    JSValue *s = slot(f, i), old = *s;
    *s = v;
    JS_FreeValue(f->e->ctx, old);
    return rc;
}

int32_t bjs_set_undefined(Frame *f, uint32_t i) { return put(f, i, JS_UNDEFINED); }
int32_t bjs_set_null(Frame *f, uint32_t i) { return put(f, i, JS_NULL); }
int32_t bjs_set_bool(Frame *f, uint32_t i, uint32_t v) { return put(f, i, JS_NewBool(f->e->ctx, v != 0)); }
int32_t bjs_set_number(Frame *f, uint32_t i, double v) { return put(f, i, JS_NewNumber(f->e->ctx, v)); }
int32_t bjs_set_text(Frame *f, uint32_t i, const uint8_t *p, size_t n) {
    return put(f, i, JS_NewStringLen(f->e->ctx, n ? (const char *)p : "", n));
}
int32_t bjs_set_buffer(Frame *f, uint32_t i, const uint8_t *p, size_t n) {
    return put(f, i, JS_NewArrayBufferCopy(f->e->ctx, n ? p : (const uint8_t *)"", n));
}
int32_t bjs_set_error(Frame *f, uint32_t i, const uint8_t *p, size_t n) {
    JSContext *ctx = f->e->ctx;
    JSValue err = JS_NewError(ctx);
    if (!JS_IsException(err) &&
        JS_DefinePropertyValueStr(ctx, err, "message", JS_NewStringLen(ctx, n ? (const char *)p : "", n),
                                  JS_PROP_WRITABLE | JS_PROP_CONFIGURABLE) < 0) {
        JS_FreeValue(ctx, err);
        err = JS_EXCEPTION;
    }
    return put(f, i, err);
}

uint32_t bjs_kind(Frame *f, uint32_t i) {
    JSValue v = *slot(f, i);
    if (JS_IsUndefined(v)) return 0;
    if (JS_IsNull(v)) return 1;
    if (JS_IsBool(v)) return 2;
    if (JS_IsNumber(v)) return 3;
    if (JS_IsString(v)) return 4;
    if (JS_IsArrayBuffer(v)) return 5;
    if (JS_IsFunction(f->e->ctx, v)) return 6;
    if (JS_IsObject(v)) return 7;
    return 8;
}

double bjs_number(Frame *f, uint32_t i) {
    double d = 0;
    JS_ToFloat64(f->e->ctx, &d, *slot(f, i));
    return d;
}

uint32_t bjs_bool(Frame *f, uint32_t i) { return JS_ToBool(f->e->ctx, *slot(f, i)) > 0; }

int32_t bjs_bytes_size(Frame *f, uint32_t i, size_t *n) {
    JSContext *ctx = f->e->ctx;
    if (f->text) JS_FreeCString(ctx, f->text);
    f->text = NULL;
    *n = 0;
    if (JS_IsArrayBuffer(*slot(f, i))) {
        if (JS_GetArrayBuffer(ctx, n, *slot(f, i)) || !JS_HasException(ctx)) return 0;
        return put(f, i, JS_EXCEPTION);
    }
    f->text = JS_ToCStringLen(ctx, n, *slot(f, i));
    return f->text ? 0 : put(f, i, JS_EXCEPTION);
}

void bjs_bytes_copy(Frame *f, uint32_t i, uint8_t *out, size_t n) {
    size_t size = n;
    const uint8_t *from = f->text ? (const uint8_t *)f->text : JS_GetArrayBuffer(f->e->ctx, &size, *slot(f, i));
    if (n && from && size >= n) memcpy(out, from, n);
}

int32_t bjs_global(Frame *f, uint32_t to) { return put(f, to, JS_GetGlobalObject(f->e->ctx)); }

int32_t bjs_get(Frame *f, uint32_t from, const uint8_t *key, size_t n, uint32_t to) {
    JSAtom atom = JS_NewAtomLen(f->e->ctx, (const char *)key, n);
    if (atom == JS_ATOM_NULL) return put(f, to, JS_EXCEPTION);
    int32_t rc = put(f, to, JS_GetProperty(f->e->ctx, *slot(f, from), atom));
    JS_FreeAtom(f->e->ctx, atom);
    return rc;
}

static void enter(Engine *e) {
    if (e->depth++ == 0) JS_UpdateStackTop(e->rt);
}

int32_t bjs_call(Frame *f, uint32_t fn, uint32_t self, uint32_t first, uint32_t argc, uint32_t to) {
    if (argc) slot(f, first + argc - 1);
    enter(f->e);
    JSValue r = JS_Call(f->e->ctx, *slot(f, fn), *slot(f, self), (int)argc, argc ? &f->slots[first] : NULL);
    f->e->depth--;
    return put(f, to, r);
}

int32_t bjs_eval(Frame *f, const uint8_t *src, size_t n, const char *name, uint32_t to) {
    char *terminated = malloc(n + 1);
    if (!terminated) abort();
    if (n) memcpy(terminated, src, n);
    terminated[n] = 0;
    enter(f->e);
    JSValue r = JS_Eval(f->e->ctx, terminated, n, name, JS_EVAL_TYPE_GLOBAL);
    f->e->depth--;
    free(terminated);
    return put(f, to, r);
}

int32_t bjs_run_job(Frame *f, uint32_t to) {
    JSContext *ctx = NULL;
    enter(f->e);
    int r = JS_ExecutePendingJob(f->e->rt, &ctx);
    f->e->depth--;
    return r < 0 ? put(f, to, JS_EXCEPTION) : r;
}

size_t bjs_rejection_count(Engine *e) { return e->rejection_count; }
void bjs_rejection(Frame *f, size_t at, uint32_t to) {
    if (at >= f->e->rejection_count) abort();
    put(f, to, JS_DupValue(f->e->ctx, f->e->rejections[at].reason));
}

static JSValue host_call(JSContext *ctx, JSValueConst self, int argc, JSValueConst *argv, int magic, JSValueConst *data) {
    Engine *e = JS_GetContextOpaque(ctx);
    Frame *f = bjs_frame_new(e, (uint32_t)argc + 1);
    for (int i = 0; i < argc; i++) f->slots[i] = JS_DupValue(ctx, argv[i]);
    f->name = e->hosts[magic].name;
    int32_t rc = e->hosts[magic].fn(f);
    JSValue out = f->slots[argc];
    f->slots[argc] = JS_UNDEFINED;
    bjs_frame_free(f);
    return rc < 0 ? JS_Throw(ctx, out) : out;
}

int32_t bjs_bind(Frame *f, const char *name, HostFn *fn, uint32_t to) {
    Engine *e = f->e;
    Host *grown = realloc(e->hosts, (e->host_count + 1) * sizeof *grown);
    char *kept = strdup(name);
    if (!grown || !kept) abort();
    e->hosts = grown;
    grown[e->host_count] = (Host){ fn, kept };
    JSValue made = JS_NewCFunctionData2(e->ctx, host_call, name, 0, e->host_count++, 0, NULL);
    if (JS_IsException(made)) return put(f, to, made);
    JSValue global = JS_GetGlobalObject(e->ctx);
    int rc = JS_SetPropertyStr(e->ctx, global, name, made);
    JS_FreeValue(e->ctx, global);
    return rc < 0 ? put(f, to, JS_EXCEPTION) : 0;
}

void bjs_run_gc(Engine *e) { JS_RunGC(e->rt); }

uint64_t bjs_held_bytes(Engine *e) { return JS_GetHeldBytes(e->rt); }

uint64_t bjs_heap_bytes(Engine *e) {
    JSMemoryUsage used;
    JS_ComputeMemoryUsage(e->rt, &used);
    return used.malloc_size > 0 ? (uint64_t)used.malloc_size : 0;
}

static const uint8_t platform_js[] = {
#embed "../js/platform.js"
};
size_t bjs_platform_size(void) { return sizeof platform_js; }
void bjs_platform_copy(uint8_t *out, size_t n) {
    if (n == sizeof platform_js) memcpy(out, platform_js, n);
}
