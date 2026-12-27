#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define SELECT "VK_LOADER_DRIVERS_SELECT"

typedef struct {
    int32_t type;
    const void *next;
    uint32_t flags;
    const void *app;
    uint32_t layer_count;
    const char *const *layers;
    uint32_t extension_count;
    const char *const *extensions;
} InstanceInfo;

typedef struct { uint32_t api, driver, vendor, device, kind, rest[1024]; } DeviceProperties;

typedef void (*Any)(void);
typedef Any (*GetProc)(void *instance, const char *name);
typedef int32_t (*CreateInstance)(const InstanceInfo *info, const void *allocator, void **instance);
typedef void (*DestroyInstance)(void *instance, const void *allocator);
typedef int32_t (*Enumerate)(void *instance, uint32_t *count, void **devices);
typedef void (*GetProperties)(void *device, DeviceProperties *out);

enum { INSTANCE_CREATE_INFO = 1, KIND_CPU = 4 };

static const struct { const char *kernel, *manifests; } KNOWN[] = {
    {"amdgpu", "*radeon_icd*"},
    {"i915", "*intel_icd*,*intel_hasvk_icd*"},
    {"xe", "*intel_icd*"},
    {"nvidia", "*nvidia_icd*"},
    {"nouveau", "*nouveau_icd*"},
};

static const char *only_driver(const char *drm) {
    DIR *dir = opendir(drm);
    if (!dir) return NULL;
    char found[64] = "";
    int mixed = 0;
    for (struct dirent *e; (e = readdir(dir));) {
        if (strncmp(e->d_name, "renderD", 7) != 0) continue;
        char path[512], target[512];
        snprintf(path, sizeof path, "%s/%s/device/driver", drm, e->d_name);
        ssize_t n = readlink(path, target, sizeof target - 1);
        if (n <= 0) { mixed = 1; break; }
        target[n] = 0;
        const char *slash = strrchr(target, '/');
        const char *name = slash ? slash + 1 : target;
        if (strlen(name) >= sizeof found || (found[0] && strcmp(found, name) != 0)) { mixed = 1; break; }
        strcpy(found, name);
    }
    closedir(dir);
    if (mixed) return NULL;
    for (size_t i = 0; i < sizeof KNOWN / sizeof *KNOWN; i++)
        if (strcmp(KNOWN[i].kernel, found) == 0) return KNOWN[i].manifests;
    return NULL;
}

static int finds_a_gpu(void) {
    void *lib = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return 0;
    int found = 0;
    void *instance = NULL;
    GetProc get = (GetProc)dlsym(lib, "vkGetInstanceProcAddr");
    CreateInstance create = get ? (CreateInstance)get(NULL, "vkCreateInstance") : NULL;
    InstanceInfo info = {.type = INSTANCE_CREATE_INFO};
    if (create && create(&info, NULL, &instance) == 0) {
        Enumerate list = (Enumerate)get(instance, "vkEnumeratePhysicalDevices");
        GetProperties describe = (GetProperties)get(instance, "vkGetPhysicalDeviceProperties");
        void *devices[16];
        uint32_t count = 16;
        if (list && describe && list(instance, &count, devices) >= 0)
            for (uint32_t i = 0; i < count; i++) {
                DeviceProperties p;
                describe(devices[i], &p);
                if (p.kind != KIND_CPU) found = 1;
            }
        DestroyInstance destroy = (DestroyInstance)get(instance, "vkDestroyInstance");
        if (destroy) destroy(instance, NULL);
    }
    dlclose(lib);
    return found;
}

int32_t bcomb_one_driver(const char *drm) {
    static const char *const USER_CHOICE[] = {"VK_DRIVER_FILES", "VK_ICD_FILENAMES", "VK_ADD_DRIVER_FILES", SELECT, "VK_LOADER_DRIVERS_DISABLE"};
    for (size_t i = 0; i < sizeof USER_CHOICE / sizeof *USER_CHOICE; i++)
        if (getenv(USER_CHOICE[i])) return 0;
    const char *manifests = only_driver(drm);
    if (!manifests || setenv(SELECT, manifests, 1) != 0) return 0;
    if (finds_a_gpu()) return 1;
    unsetenv(SELECT);
    return -1;
}
