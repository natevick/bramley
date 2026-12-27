#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#import <QuartzCore/QuartzCore.h>
#include <stdlib.h>
#include <string.h>
#include "ui_types.h"
#include "ui_abi.h"
#import "paint_mac.h"

enum { ROWS = 40 };
static QuadInst quads[ROWS + 2];
static TextRun runs[ROWS];
static char words[] = "A song by somebody, on an album";
static uint8_t cover[64 * 64 * 4];
static ImageInst art[ROWS];
static int bad, checks;

static uint32_t scene(uint32_t w, uint32_t h, float at, bool frost) {
    memset(quads, 0, sizeof quads);
    quads[0].rect = (blood_f32x4){ 0, 0, (float)w, (float)h };
    quads[0].fill = (blood_f16x4){ (_Float16)0.02f, (_Float16)0.02f, (_Float16)0.03f, 1 };
    for (int i = 0; i < ROWS; i++) {
        float y = (float)i * 44 - at;
        QuadInst *q = &quads[i + 1];
        q->rect = (blood_f32x4){ 60, y + 4, (float)w - 80, 36 };
        q->radii = (blood_f16x4){ 6, 6, 6, 6 };
        q->fill = (blood_f16x4){ (_Float16)(0.02f * (float)(i % 7)), (_Float16)0.05f, (_Float16)0.1f, 1 };
        runs[i] = (TextRun){ .rect = { 80, y + 10, 300, 24 }, .byte_off = (uint32_t)i % 9, .byte_len = 20, .size_milli = 14 * 16, .rgba = { 230, 230, 240, 255 } };
        art[i] = (ImageInst){ .rect = { 12, y + 4, 36, 36 }, .uv = { 0, 0, 1, 1 }, .tint = { 1, 1, 1, 1 }, .image = 1 };
    }
    if (!frost) return ROWS + 1;
    quads[ROWS + 1] = (QuadInst){ .rect = { 40, 40, (float)w / 2, (float)h / 2 }, .radii = { 12, 12, 12, 12 }, .fill = { 0, 0, 0, (_Float16)0.2f }, .border = { 0, 0, 0, 1 }, .flags = 4u | 16u };
    return ROWS + 2;
}

static void check(UiMetal *m, BloodPaintLayer *layer, const char *name, uint32_t w, uint32_t h, float scale, float at, bool frost) {
    @autoreleasepool {
        uint32_t n = scene(w, h, at, frost), pw = (uint32_t)((float)w * scale), ph = (uint32_t)((float)h * scale);
        checks++;
        if (!ui_metal_render_frame(m, quads, n, NULL, 0, NULL, 0, runs, ROWS, (const uint8_t *)words, sizeof words, NULL, 0, art, ROWS, NULL, 0, 0, UI_METAL_FRAME_NO_GLYPH_BUDGET)) {
            printf("FAIL %s: no frame\n", name);
            bad++;
            return;
        }
        IOSurfaceRef shown = (__bridge IOSurfaceRef)layer.contents;
        size_t size = (size_t)pw * ph * 4, off = 0;
        int gap = 0;
        if (!shown || IOSurfaceGetWidth(shown) != pw || IOSurfaceGetHeight(shown) != ph) {
            printf("FAIL %s: the layer holds no %ux%u picture\n", name, pw, ph);
            bad++;
            return;
        }
        uint8_t *want = malloc(size);
        if (ui_metal_read_pixels(m, want, size) != size) {
            printf("FAIL %s: no pixels\n", name);
            bad++;
            free(want);
            return;
        }
        IOSurfaceLock(shown, kIOSurfaceLockReadOnly, NULL);
        const uint8_t *got = IOSurfaceGetBaseAddress(shown);
        for (uint32_t y = 0; y < ph; y++)
            for (uint32_t x = 0; x < pw * 4; x++) {
                int d = abs(got[y * IOSurfaceGetBytesPerRow(shown) + x] - want[(size_t)y * pw * 4 + x]);
                off += d > 0;
                if (d > gap) gap = d;
            }
        IOSurfaceUnlock(shown, kIOSurfaceLockReadOnly, NULL);
        free(want);
        if (gap > 1) {
            printf("FAIL %s at %g: %zu bytes are not those of a fresh picture, by up to %d levels\n", name, at, off, gap);
            bad++;
        }
    }
}

int main(void) {
    BloodPaintLayer *layer = [BloodPaintLayer layer];
    UiMetal *m = ui_metal_create((__bridge void *)layer, 600, 400, 2, false);
    if (!m) { printf("FAIL no renderer\n"); return 1; }
    for (size_t i = 0; i < sizeof cover; i++) cover[i] = i % 4 == 3 ? 255 : (uint8_t)(i * 7 / 64);
    ui_metal_upload_image(m, 1, cover, sizeof cover, 64, 64);
    for (int i = 0; i < 12; i++) check(m, layer, "scrolling", 600, 400, 2, (float)(i * 13 % 90), false);
    for (int i = 0; i < 12; i++) check(m, layer, "frosted", 600, 400, 2, (float)(i / 4 * 5), i % 4 != 3);
    for (uint32_t i = 1; i < 12; i++) {
        ui_metal_resize(m, 600 + i * 17, 400 + i * 9, 2);
        check(m, layer, "resizing", 600 + i * 17, 400 + i * 9, 2, 20, false);
    }
    for (int i = 0; i < 6; i++) {
        float scale = i % 2 ? 2 : 1;
        ui_metal_resize(m, 640, 400, scale);
        check(m, layer, "other display", 640, 400, scale, 30, false);
        check(m, layer, "other display", 640, 400, scale, 40, false);
    }
    for (int i = 0; i < 3; i++) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 2.2, false);
        check(m, layer, "after a rest", 640, 400, 2, (float)(50 + i * 7), false);
    }
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bramley-layer.png"];
    checks++;
    if (!ui_metal_screenshot(m, path.UTF8String) || [NSData dataWithContentsOfFile:path].length < 5000) { printf("FAIL no screenshot\n"); bad++; }
    [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
    ui_metal_destroy(m);
    printf("%s %d of %d checks\n", bad || checks < 50 ? "FAIL" : "PASS", checks - bad, checks);
    return bad || checks < 50;
}
