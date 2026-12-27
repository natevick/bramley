#include <stddef.h>
#include <stdint.h>
#include <string.h>

static const uint8_t app_js[] = {
#embed "../js/app.js"
};

size_t beng_app_size(void) { return sizeof app_js; }

void beng_app_copy(uint8_t *out, size_t n) {
    if (n == sizeof app_js) memcpy(out, app_js, n);
}
