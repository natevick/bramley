#define _GNU_SOURCE
#include <dlfcn.h>
#include <openssl/bn.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define GROUP 128
#define KEY 16

#define NEEDED(X) \
    X(BN_CTX_free) X(BN_CTX_new) X(BN_bin2bn) X(BN_bn2bin) X(BN_bn2binpad) X(BN_clear_free) X(BN_cmp) X(BN_dup) X(BN_free) \
    X(BN_get_rfc2409_prime_1024) X(BN_is_one) X(BN_is_zero) X(BN_mod_exp) X(BN_new) X(BN_num_bits) X(BN_set_flags) \
    X(BN_set_word) X(BN_sub_word) X(EVP_CIPHER_CTX_free) X(EVP_CIPHER_CTX_new) X(EVP_CipherFinal_ex) \
    X(EVP_CipherInit_ex) X(EVP_CipherUpdate) X(EVP_aes_128_cbc) X(EVP_sha256) X(HMAC)
#define HOLD(name) static __typeof__(name) *lib_##name;
#define FIND(name) if (!(lib_##name = (__typeof__(lib_##name))dlsym(lib, #name))) return;
NEEDED(HOLD)

typedef struct { BIGNUM *p, *priv, *pub; } desk_dh;

static pthread_once_t once = PTHREAD_ONCE_INIT;
static int found;

static void find(void) {
    static const char *const files[] = {"libcrypto.so.4", "libcrypto.so.3"};
    void *lib = NULL;
    for (int i = 0; i < 4 && !lib; i++) lib = dlopen(files[i % 2], RTLD_NOW | (i < 2 ? RTLD_NOLOAD : 0));
    if (!lib) return;
    NEEDED(FIND)
    found = 1;
}

static int ready(void) {
    pthread_once(&once, find);
    return found;
}

void desk_dh_free(desk_dh *d) {
    if (ready()) {
        lib_BN_free(d->p);
        lib_BN_clear_free(d->priv);
        lib_BN_free(d->pub);
    }
    free(d);
}

desk_dh *desk_dh_new(void) {
    if (!ready()) return NULL;
    desk_dh *d = calloc(1, sizeof *d);
    BN_CTX *ctx = lib_BN_CTX_new();
    BIGNUM *g = lib_BN_new();
    unsigned char raw[GROUP];
    int ok = 0;
    if (d && ctx && g && getentropy(raw, sizeof raw) == 0) {
        d->p = lib_BN_get_rfc2409_prime_1024(NULL);
        d->priv = lib_BN_bin2bn(raw, sizeof raw, NULL);
        d->pub = lib_BN_new();
        if (d->p && d->priv && d->pub && lib_BN_set_word(g, 2)) {
            lib_BN_set_flags(d->priv, BN_FLG_CONSTTIME);
            ok = lib_BN_mod_exp(d->pub, g, d->priv, d->p, ctx);
        }
    }
    explicit_bzero(raw, sizeof raw);
    lib_BN_free(g);
    lib_BN_CTX_free(ctx);
    if (ok) return d;
    if (d) desk_dh_free(d);
    return NULL;
}

size_t desk_dh_public(desk_dh *d, unsigned char *out, size_t room) {
    size_t n = ((size_t)lib_BN_num_bits(d->pub) + 7) / 8;
    if (n > room) return 0;
    return (size_t)lib_BN_bn2bin(d->pub, out);
}

int desk_dh_key(desk_dh *d, const unsigned char *peer, size_t n, unsigned char *out, size_t room) {
    unsigned char shared[GROUP], prk[32], okm[32], zero[32] = {0}, one = 1;
    unsigned int len = 0;
    int ok = 0;
    if (n == 0 || n > GROUP || room != KEY) return 0;
    BN_CTX *ctx = lib_BN_CTX_new();
    BIGNUM *y = lib_BN_bin2bn(peer, (int)n, NULL), *s = lib_BN_new(), *top = lib_BN_dup(d->p);
    if (ctx && y && s && top && lib_BN_sub_word(top, 1) && !lib_BN_is_zero(y) && !lib_BN_is_one(y) && lib_BN_cmp(y, top) < 0 &&
        lib_BN_mod_exp(s, y, d->priv, d->p, ctx) && lib_BN_bn2binpad(s, shared, GROUP) == GROUP &&
        lib_HMAC(lib_EVP_sha256(), zero, sizeof zero, shared, GROUP, prk, &len) &&
        lib_HMAC(lib_EVP_sha256(), prk, sizeof prk, &one, 1, okm, &len)) {
        memcpy(out, okm, KEY);
        ok = 1;
    }
    explicit_bzero(shared, sizeof shared);
    explicit_bzero(prk, sizeof prk);
    explicit_bzero(okm, sizeof okm);
    lib_BN_clear_free(s);
    lib_BN_free(y);
    lib_BN_free(top);
    lib_BN_CTX_free(ctx);
    return ok;
}

int desk_random(unsigned char *out, size_t n) {
    for (size_t at = 0; at < n; at += 256)
        if (getentropy(out + at, n - at < 256 ? n - at : 256)) return 0;
    return 1;
}

void desk_cleanse(unsigned char *p, size_t n) { explicit_bzero(p, n); }

int64_t desk_aes(int encrypt, const unsigned char *key, size_t key_len, const unsigned char *iv, size_t iv_len,
                 const unsigned char *in, size_t n, unsigned char *out, size_t room) {
    int a = 0, b = 0;
    int64_t total = -1;
    if (!ready() || key_len != KEY || iv_len != KEY || n > 1 << 20 || room < n + KEY) return -1;
    EVP_CIPHER_CTX *c = lib_EVP_CIPHER_CTX_new();
    if (c && lib_EVP_CipherInit_ex(c, lib_EVP_aes_128_cbc(), NULL, key, iv, encrypt) &&
        lib_EVP_CipherUpdate(c, out, &a, in, (int)n) && lib_EVP_CipherFinal_ex(c, out + a, &b)) total = a + b;
    lib_EVP_CIPHER_CTX_free(c);
    if (total < 0) explicit_bzero(out, room);
    return total;
}
