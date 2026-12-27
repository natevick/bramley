#define _GNU_SOURCE
#include <curl/curl.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifndef __APPLE__
#include <dlfcn.h>
#include <openssl/ssl.h>
#include <stdio.h>
#include <sys/eventfd.h>
#endif

extern int32_t bnet_on_body(uint64_t state, const uint8_t *p, size_t n);
extern int32_t bnet_on_header(uint64_t state, const uint8_t *p, size_t n);
extern int32_t bnet_on_request(uint64_t state);

typedef struct {
    CURL *curl;
    struct curl_slist *headers;
} Easy;

static uint64_t id_of(void *state) { return (uint64_t)(uintptr_t)state; }

static size_t on_body(char *p, size_t size, size_t count, void *state) {
    size_t n = size * count;
    return bnet_on_body(id_of(state), (const uint8_t *)p, n) == 0 ? n : CURL_WRITEFUNC_ERROR;
}

static size_t on_header(char *p, size_t size, size_t count, void *state) {
    size_t n = size * count;
    return bnet_on_header(id_of(state), (const uint8_t *)p, n) == 0 ? n : CURL_WRITEFUNC_ERROR;
}

static int on_request(void *state, char *ip, char *local_ip, int port, int local_port) {
    (void)ip, (void)local_ip, (void)port, (void)local_port;
    return bnet_on_request(id_of(state)) == 0 ? CURL_PREREQFUNC_OK : CURL_PREREQFUNC_ABORT;
}

#ifdef __APPLE__
int32_t bnet_easy_share_trust(Easy *e) {
    (void)e;
    return CURLE_OK;
}

int32_t bnet_shares_trust(void) { return 0; }
#else
static pthread_once_t trust_once = PTHREAD_ONCE_INIT;
static X509_STORE *trust;

#define FROM_CRYPTO(X) X(OPENSSL_version_major) X(X509_STORE_new) X(X509_STORE_free) X(X509_STORE_load_locations) X(X509_STORE_set_flags)
#define FROM_SSL(X) X(SSL_CTX_set1_cert_store)
#define HOLD(name) static __typeof__(name) *lib_##name;
#define FIND(name) if (!(lib_##name = (__typeof__(lib_##name))dlsym(lib, #name))) return 0;
FROM_CRYPTO(HOLD)
FROM_SSL(HOLD)

static void *loaded(const char *name, unsigned major) {
    char file[32];
    snprintf(file, sizeof file, "%s.so.%u", name, major);
    return dlopen(file, RTLD_NOW | RTLD_NOLOAD);
}

static int finds_curls_openssl(const char *version) {
    unsigned major = 0;
    if (!version || sscanf(version, "OpenSSL/%u.", &major) != 1 || (major != 3 && major != 4)) return 0;
    void *lib = loaded("libcrypto", major);
    if (!lib) return 0;
    FROM_CRYPTO(FIND)
    lib = loaded("libssl", major);
    if (!lib) return 0;
    FROM_SSL(FIND)
    return lib_OPENSSL_version_major() == major;
}

static void load_trust(void) {
    const curl_version_info_data *built = curl_version_info(CURLVERSION_NOW);
    int knows_paths = built->age >= CURLVERSION_SEVENTH && (built->cainfo || built->capath);
    if (!knows_paths || !finds_curls_openssl(built->ssl_version)) return;
    X509_STORE *made = lib_X509_STORE_new();
    if (!made) return;
    if (!lib_X509_STORE_load_locations(made, built->cainfo, built->capath) ||
        !lib_X509_STORE_set_flags(made, X509_V_FLAG_TRUSTED_FIRST | X509_V_FLAG_PARTIAL_CHAIN)) {
        lib_X509_STORE_free(made);
        return;
    }
    trust = made;
}

static CURLcode use_trust(CURL *curl, void *context, void *state) {
    (void)curl, (void)state;
    lib_SSL_CTX_set1_cert_store(context, trust);
    return CURLE_OK;
}

int32_t bnet_shares_trust(void) {
    pthread_once(&trust_once, load_trust);
    return trust != NULL;
}

int32_t bnet_easy_share_trust(Easy *e) {
    pthread_once(&trust_once, load_trust);
    if (!trust) return CURLE_OK;
    CURLcode rc = curl_easy_setopt(e->curl, CURLOPT_SSL_CTX_FUNCTION, use_trust);
    if (!rc) rc = curl_easy_setopt(e->curl, CURLOPT_CAINFO, NULL);
    return rc ? rc : curl_easy_setopt(e->curl, CURLOPT_CAPATH, NULL);
}
#endif

CURLM *bnet_pool_new(int64_t idle) {
    CURLM *m = curl_multi_init();
    if (m) curl_multi_setopt(m, CURLMOPT_MAXCONNECTS, (long)idle);
    return m;
}
void bnet_pool_free(CURLM *m) { curl_multi_cleanup(m); }
int32_t bnet_pool_step(CURLM *m) {
    int running = 0;
    return curl_multi_perform(m, &running);
}
int32_t bnet_pool_wait(CURLM *m, int32_t bell, int32_t ms) {
    struct curl_waitfd ring = { .fd = bell, .events = CURL_WAIT_POLLIN };
    return curl_multi_poll(m, &ring, bell >= 0, ms, NULL);
}
uint64_t bnet_pool_done(CURLM *m, int32_t *rc) {
    int left = 0;
    CURLMsg *msg;
    while ((msg = curl_multi_info_read(m, &left))) {
        if (msg->msg != CURLMSG_DONE) continue;
        char *state = NULL;
        *rc = msg->data.result;
        curl_easy_getinfo(msg->easy_handle, CURLINFO_PRIVATE, &state);
        return id_of(state);
    }
    return 0;
}

Easy *bnet_easy_new(uint64_t state) {
    Easy *e = calloc(1, sizeof *e);
    if (!e) return NULL;
    e->curl = curl_easy_init();
    void *p = (void *)(uintptr_t)state;
    if (!e->curl || curl_easy_setopt(e->curl, CURLOPT_PRIVATE, p) ||
        curl_easy_setopt(e->curl, CURLOPT_WRITEFUNCTION, on_body) || curl_easy_setopt(e->curl, CURLOPT_WRITEDATA, p) ||
        curl_easy_setopt(e->curl, CURLOPT_HEADERFUNCTION, on_header) || curl_easy_setopt(e->curl, CURLOPT_HEADERDATA, p) ||
        curl_easy_setopt(e->curl, CURLOPT_PREREQFUNCTION, on_request) || curl_easy_setopt(e->curl, CURLOPT_PREREQDATA, p)) {
        curl_easy_cleanup(e->curl);
        free(e);
        return NULL;
    }
    return e;
}
void bnet_easy_free(Easy *e) {
    curl_easy_cleanup(e->curl);
    curl_slist_free_all(e->headers);
    free(e);
}
int32_t bnet_easy_text(Easy *e, int32_t option, const char *v) { return curl_easy_setopt(e->curl, (CURLoption)option, v); }
int32_t bnet_easy_long(Easy *e, int32_t option, int64_t v) { return curl_easy_setopt(e->curl, (CURLoption)option, (long)v); }
int32_t bnet_easy_body(Easy *e, const uint8_t *p, size_t n) {
    CURLcode rc = curl_easy_setopt(e->curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)n);
    return rc ? rc : curl_easy_setopt(e->curl, CURLOPT_COPYPOSTFIELDS, n ? (const char *)p : "");
}
int32_t bnet_easy_header(Easy *e, const char *line) {
    struct curl_slist *grown = curl_slist_append(e->headers, line);
    if (!grown) return CURLE_OUT_OF_MEMORY;
    e->headers = grown;
    return curl_easy_setopt(e->curl, CURLOPT_HTTPHEADER, grown);
}
int32_t bnet_easy_start(Easy *e, CURLM *m) { return curl_multi_add_handle(m, e->curl); }
int32_t bnet_easy_stop(Easy *e, CURLM *m) { return curl_multi_remove_handle(m, e->curl); }

int64_t bnet_easy_bytes_sent(Easy *e) {
    curl_off_t sent = 0;
    return curl_easy_getinfo(e->curl, CURLINFO_SIZE_UPLOAD_T, &sent) ? 0 : (int64_t)sent;
}
const char *bnet_error(int32_t rc) { return curl_easy_strerror((CURLcode)rc); }

#ifndef __APPLE__
int32_t bnet_bell_new(void) { return eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK); }
void bnet_bell_ring(int32_t bell) {
    uint64_t one = 1;
    ssize_t n = write(bell, &one, sizeof one);
    (void)n;
}
void bnet_bell_answer(int32_t bell) {
    uint64_t rings;
    ssize_t n = read(bell, &rings, sizeof rings);
    (void)n;
}
void bnet_bell_close(int32_t bell) { if (bell >= 0) close(bell); }
#endif
void bnet_bell_wait(int32_t bell, int32_t ms) { poll(&(struct pollfd){ .fd = bell, .events = POLLIN }, 1, ms); }

struct errand { uint64_t (*run)(uint64_t); uint64_t state; };

static void *run_errand(void *raw) {
    struct errand e = *(struct errand *)raw;
    free(raw);
#ifdef __APPLE__
    pthread_setname_np("bramley-net");
#else
    pthread_setname_np(pthread_self(), "bramley-net");
#endif
    e.run(e.state);
    return NULL;
}

int32_t bnet_thread_start(uint64_t *thread, uint64_t (*run)(uint64_t), uint64_t state) {
    struct errand *e = malloc(sizeof *e);
    if (!e) return -1;
    *e = (struct errand){ run, state };
    pthread_t started;
    if (pthread_create(&started, NULL, run_errand, e)) {
        free(e);
        return -1;
    }
    *thread = (uint64_t)started;
    return 0;
}
void bnet_thread_join(uint64_t thread) { pthread_join((pthread_t)thread, NULL); }
