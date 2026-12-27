#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

struct wl_proxy;
typedef void (*Call)(void);

static struct wl_proxy *toplevel;

static void *wait_for_file(void *path) {
    while (access(path, F_OK) != 0) usleep(20000);
    void (*ask)(struct wl_proxy *, uint32_t, ...) = dlsym(RTLD_NEXT, "wl_proxy_marshal");
    ask(toplevel, 13);
    return NULL;
}

int wl_proxy_add_listener(struct wl_proxy *proxy, Call *calls, void *data) {
    int (*real)(struct wl_proxy *, Call *, void *) = dlsym(RTLD_NEXT, "wl_proxy_add_listener");
    const char *(*kind)(struct wl_proxy *) = dlsym(RTLD_NEXT, "wl_proxy_get_class");
    char *path = getenv("HIDE_WHEN");
    if (path && !toplevel && strcmp(kind(proxy), "xdg_toplevel") == 0) {
        toplevel = proxy;
        pthread_t t;
        pthread_create(&t, NULL, wait_for_file, path);
    }
    return real(proxy, calls, data);
}
