#import <AppKit/AppKit.h>
#import <IOSurface/IOSurfaceRef.h>
#include <dlfcn.h>

static NSView *drawn(NSView *in) {
    if ([in.layer isKindOfClass:NSClassFromString(@"BloodPaintLayer")] || [in.layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]) return in;
    for (NSView *v in in.subviews) {
        NSView *found = drawn(v);
        if (found) return found;
    }
    return nil;
}

static bool laid_out(IOSurfaceRef s, double scale, double bar) {
    size_t w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), row = IOSurfaceGetBytesPerRow(s);
    size_t line = h - (size_t)(bar * scale), x = w - 4;
    IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *base = IOSurfaceGetBaseAddress(s);
    const uint8_t *rule = base + line * row + x * 4, *near = base + (line + (size_t)(4 * scale)) * row + x * 4;
    int gap = abs(rule[0] - near[0]) + abs(rule[1] - near[1]) + abs(rule[2] - near[2]);
    IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
    return gap > 24;
}

static void tell(const char *step) {
    NSWindow *w = NSApp.windows.firstObject;
    NSView *v = drawn(w.contentView.superview ?: w.contentView);
    id shown = v.layer.contents;
    size_t pw = 0, ph = 0;
    if (shown && CFGetTypeID((__bridge CFTypeRef)shown) == IOSurfaceGetTypeID()) {
        pw = IOSurfaceGetWidth((__bridge IOSurfaceRef)shown);
        ph = IOSurfaceGetHeight((__bridge IOSurfaceRef)shown);
    }
    CGFloat scale = w.backingScaleFactor;
    bool fits = pw == (size_t)(v.bounds.size.width * scale) && ph == (size_t)(v.bounds.size.height * scale);
    fprintf(stderr, "move %s: window=%ld layer=%s view=%gx%g scale=%g picture=%zux%zu %s %s visible=%d full=%d\n", step, (long)w.windowNumber, v.layer.className.UTF8String, v.bounds.size.width, v.bounds.size.height, scale, pw, ph, fits ? "fits" : "NO FIT", pw && laid_out((__bridge IOSurfaceRef)shown, scale, v.bounds.size.width < 640 ? 86 : 56) ? "laid-out" : "OLD LAYOUT", w.visible, (w.styleMask & NSWindowStyleMaskFullScreen) != 0);
}

static void keep(NSWindow *w, const char *name) {
    CGImageRef (*photo)(CGRect, uint32_t, uint32_t, uint32_t) = (CGImageRef (*)(CGRect, uint32_t, uint32_t, uint32_t))dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    const char *into = getenv("BRAMLEY_MOVES");
    CGImageRef image = photo ? photo(CGRectNull, 8, (uint32_t)w.windowNumber, 1) : NULL;
    if (!image) { fprintf(stderr, "move %s: no photograph\n", name); return; }
    NSData *png = [[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:[NSString stringWithFormat:@"%s/%s.png", into, name] atomically:YES];
    CGImageRelease(image);
}

static void at(double when, void (^what)(NSWindow *)) {
    NSTimer *t = [NSTimer timerWithTimeInterval:when repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        what(NSApp.windows.firstObject);
    }];
    [NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes];
}

__attribute__((constructor)) static void start(void) {
    if (!getenv("BRAMLEY_MOVES")) return;
    at(2, ^(NSWindow *w) { tell("opened"); keep(w, "opened"); });
    for (int i = 0; i < 40; i++)
        at(3 + i * 0.05, ^(NSWindow *w) {
            NSRect r = w.frame;
            r.size.width += i < 20 ? 14 : -9;
            r.size.height += i < 20 ? -7 : 5;
            [w setFrame:r display:YES];
        });
    at(2.9, ^(NSWindow *w) { [drawn(w.contentView.superview) viewWillStartLiveResize]; });
    at(3.52, ^(NSWindow *w) { tell("dragging wider"); keep(w, "drag"); });
    at(4.52, ^(NSWindow *w) { tell("dragging back"); (void)w; });
    at(5.2, ^(NSWindow *w) { [drawn(w.contentView.superview) viewDidEndLiveResize]; });
    at(5.5, ^(NSWindow *w) { tell("resized"); (void)w; });
    at(6, ^(NSWindow *w) { [w toggleFullScreen:nil]; });
    at(9.5, ^(NSWindow *w) { tell("full screen"); keep(w, "full"); });
    at(10, ^(NSWindow *w) { [w toggleFullScreen:nil]; });
    at(13, ^(NSWindow *w) { tell("window again"); (void)w; });
    at(13.5, ^(NSWindow *w) { [w orderOut:nil]; });
    at(15, ^(NSWindow *w) { tell("hidden"); [w orderFront:nil]; });
    at(16.5, ^(NSWindow *w) { tell("shown again"); keep(w, "again"); });
    at(17, ^(NSWindow *w) { [w miniaturize:nil]; });
    at(18.5, ^(NSWindow *w) { [w deminiaturize:nil]; });
    at(20.5, ^(NSWindow *w) { tell("back from the dock"); (void)w; });
}
