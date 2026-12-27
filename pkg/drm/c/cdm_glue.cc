#include <cstddef>
#include <cstdint>

extern "C" {

struct ShimCallbacks {
  void* ctx;
  void (*on_initialized)(void* ctx, bool success);
  void (*on_new_session)(void* ctx, uint32_t promise_id, const char* sid, uint32_t sid_len);
  void (*on_resolve)(void* ctx, uint32_t promise_id);
  void (*on_reject)(void* ctx, uint32_t promise_id, uint32_t exception, uint32_t system_code, const char* msg, uint32_t msg_len);
  void (*on_message)(void* ctx, const char* sid, uint32_t sid_len, uint32_t type, const char* msg, uint32_t msg_len);
  void (*on_key)(void* ctx, const char* sid, uint32_t sid_len, const uint8_t* kid, uint32_t kid_len, uint32_t status, uint32_t system_code);
  void (*on_keys_done)(void* ctx, const char* sid, uint32_t sid_len, bool has_additional_usable_key);
  void (*on_expiration)(void* ctx, const char* sid, uint32_t sid_len, double expiry);
  void (*on_closed)(void* ctx, const char* sid, uint32_t sid_len);
  void (*on_log)(void* ctx, const char* msg);
};

int shim_load(const char* path, char* err, uint32_t err_cap);
const char* shim_cdm_version();
int shim_requested_host_version();
void* shim_create(int interface_version, const ShimCallbacks* callbacks);
void shim_initialize(void* handle, bool allow_persistent_state);
void shim_set_server_certificate(void* handle, uint32_t promise_id, const uint8_t* data, uint32_t size);
void shim_create_session(void* handle, uint32_t promise_id, uint32_t init_data_type, const uint8_t* init_data, uint32_t init_data_size);
void shim_update_session(void* handle, uint32_t promise_id, const char* sid, uint32_t sid_len, const uint8_t* response, uint32_t response_size);
void shim_close_session(void* handle, uint32_t promise_id, const char* sid, uint32_t sid_len);
void shim_remove_session(void* handle, uint32_t promise_id, const char* sid, uint32_t sid_len);
uint32_t shim_decrypt(void* handle, uint32_t scheme, uint32_t crypt_blocks, uint32_t skip_blocks, const uint8_t* data, uint32_t data_size, const uint8_t* key_id, uint32_t key_id_size, const uint8_t* iv, uint32_t iv_size, const uint32_t* subsample_pairs, uint32_t num_subsamples, int64_t timestamp, uint8_t* out, uint32_t out_capacity, uint32_t* out_size);
void shim_pump(void* handle);
int64_t shim_next_timer_ms(void* handle);
void shim_destroy(void* handle);

void bdrm_on_initialized(uint64_t state, uint32_t ok);
void bdrm_on_new_session(uint64_t state, uint32_t promise, const uint8_t* sid, size_t sid_len);
void bdrm_on_resolve(uint64_t state, uint32_t promise);
void bdrm_on_reject(uint64_t state, uint32_t promise, uint32_t exception, uint32_t code, const uint8_t* msg, size_t len);
void bdrm_on_message(uint64_t state, const uint8_t* sid, size_t sid_len, uint32_t kind, const uint8_t* msg, size_t len);
void bdrm_on_key(uint64_t state, const uint8_t* sid, size_t sid_len, const uint8_t* kid, size_t kid_len, uint32_t status);
void bdrm_on_keys_done(uint64_t state, const uint8_t* sid, size_t sid_len);
void bdrm_on_expiration(uint64_t state, const uint8_t* sid, size_t sid_len, double expiry);
void bdrm_on_closed(uint64_t state, const uint8_t* sid, size_t sid_len);
void bdrm_on_log(uint64_t state, const char* msg);
}

namespace {

uint64_t id(void* ctx) { return reinterpret_cast<uintptr_t>(ctx); }
const uint8_t* u8(const char* p) { return reinterpret_cast<const uint8_t*>(p); }
const char* chars(const uint8_t* p) { return reinterpret_cast<const char*>(p); }
size_t size(const void* p, uint32_t n) { return p ? n : 0; }

const ShimCallbacks kCallbacks = {
    nullptr,
    [](void* c, bool ok) { bdrm_on_initialized(id(c), ok); },
    [](void* c, uint32_t promise, const char* sid, uint32_t n) { bdrm_on_new_session(id(c), promise, u8(sid), size(sid, n)); },
    [](void* c, uint32_t promise) { bdrm_on_resolve(id(c), promise); },
    [](void* c, uint32_t promise, uint32_t exception, uint32_t code, const char* msg, uint32_t n) { bdrm_on_reject(id(c), promise, exception, code, u8(msg), size(msg, n)); },
    [](void* c, const char* sid, uint32_t sn, uint32_t kind, const char* msg, uint32_t n) { bdrm_on_message(id(c), u8(sid), size(sid, sn), kind, u8(msg), size(msg, n)); },
    [](void* c, const char* sid, uint32_t sn, const uint8_t* kid, uint32_t kn, uint32_t status, uint32_t) { bdrm_on_key(id(c), u8(sid), size(sid, sn), kid, size(kid, kn), status); },
    [](void* c, const char* sid, uint32_t n, bool) { bdrm_on_keys_done(id(c), u8(sid), size(sid, n)); },
    [](void* c, const char* sid, uint32_t n, double expiry) { bdrm_on_expiration(id(c), u8(sid), size(sid, n), expiry); },
    [](void* c, const char* sid, uint32_t n) { bdrm_on_closed(id(c), u8(sid), size(sid, n)); },
    [](void* c, const char* msg) { bdrm_on_log(id(c), msg); },
};

}

extern "C" {

int32_t bdrm_load(const char* path, uint8_t* err, size_t cap) { return shim_load(path, reinterpret_cast<char*>(err), static_cast<uint32_t>(cap)); }
const char* bdrm_version() { return shim_cdm_version(); }
int32_t bdrm_host_version() { return shim_requested_host_version(); }

void* bdrm_create(int32_t interface_version, uint64_t state) {
  ShimCallbacks callbacks = kCallbacks;
  callbacks.ctx = reinterpret_cast<void*>(static_cast<uintptr_t>(state));
  return shim_create(interface_version, &callbacks);
}

void bdrm_initialize(void* h, uint32_t persistent) { shim_initialize(h, persistent != 0); }

void bdrm_set_server_certificate(void* h, uint32_t promise, const uint8_t* p, size_t n) {
  shim_set_server_certificate(h, promise, p, static_cast<uint32_t>(n));
}

void bdrm_create_session(void* h, uint32_t promise, uint32_t type, const uint8_t* p, size_t n) {
  shim_create_session(h, promise, type, p, static_cast<uint32_t>(n));
}

void bdrm_update_session(void* h, uint32_t promise, const uint8_t* sid, size_t sid_len, const uint8_t* p, size_t n) {
  shim_update_session(h, promise, chars(sid), static_cast<uint32_t>(sid_len), p, static_cast<uint32_t>(n));
}

void bdrm_close_session(void* h, uint32_t promise, const uint8_t* sid, size_t n) {
  shim_close_session(h, promise, chars(sid), static_cast<uint32_t>(n));
}

void bdrm_remove_session(void* h, uint32_t promise, const uint8_t* sid, size_t n) {
  shim_remove_session(h, promise, chars(sid), static_cast<uint32_t>(n));
}

uint32_t bdrm_decrypt(void* h, uint32_t scheme, uint32_t crypt, uint32_t skip, const uint8_t* data, size_t n, const uint8_t* kid, size_t kid_len, const uint8_t* iv, size_t iv_len, const uint32_t* pairs, size_t pair_words, int64_t timestamp, uint8_t* out, size_t cap, uint32_t* out_size) {
  return shim_decrypt(h, scheme, crypt, skip, data, static_cast<uint32_t>(n), kid, static_cast<uint32_t>(kid_len), iv, static_cast<uint32_t>(iv_len), pairs, static_cast<uint32_t>(pair_words / 2), timestamp, out, static_cast<uint32_t>(cap), out_size);
}

void bdrm_pump(void* h) { shim_pump(h); }
int64_t bdrm_next_timer_ms(void* h) { return shim_next_timer_ms(h); }
void bdrm_destroy(void* h) { shim_destroy(h); }

}
