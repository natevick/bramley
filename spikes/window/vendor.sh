#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
src=${1:-$root/.blood-src}
new=$(mktemp -d "$root/pkg/.vendor.XXXXXX")
trap 'rm -rf "$new"' EXIT
git -C "$src" archive -o "$new/ui.tar" v0.0.21 pkg/ui pkg/abi pkg/verify
tar -xf "$new/ui.tar" -C "$new"
text=$new/pkg/ui/linux/text_linux.c
sed -i 's/memset(t->atlas, 0, (size_t)UI_ATLAS_DIM \* UI_ATLAS_DIM);/memset(t->atlas, 0, (size_t)(t->shelf_y + t->shelf_h) * UI_ATLAS_DIM);/' "$text"
grep -q 'shelf_h) \* UI_ATLAS_DIM);' "$text" || { echo "vendor: the glyph atlas is cleared somewhere else now" >&2; exit 1; }
shell=$new/pkg/ui/linux/shell_linux.c
sed -i -e 's/^UI_LINUX_INTERNAL int ui_linux_poll_fds(/int (*blood_ui_rest)(struct pollfd *, nfds_t, int);\n\n&/' \
  -e 's/int ready = poll(fds, n, timeout);/int ready = blood_ui_rest ? blood_ui_rest(fds, n, timeout) : poll(fds, n, timeout);/' "$shell"
[ "$(grep -c blood_ui_rest "$shell")" = 2 ] || { echo "vendor: the window waits somewhere else now" >&2; exit 1; }
mac=$new/pkg/ui/mac/shell_mac.m
sed -i -e 's/^static uint64_t blood_ui_poll_impl($/NSEvent *(*blood_ui_next)(NSDate *);\n\n&/' \
  -e 's/^        NSEvent \*e = \[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES\];$/        NSEvent *e = blood_ui_next \&\& wait_ms \&\& !has_pending ? blood_ui_next(until) : [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];/' "$mac"
[ "$(grep -c blood_ui_next "$mac")" = 2 ] || { echo "vendor: the Mac window waits somewhere else now" >&2; exit 1; }
sed -i -e '/NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |$/{N;s/ |\n *NSWindowStyleMaskFullSizeContentView;$/;/}' \
  -e '/^            win\.titlebarAppearsTransparent = YES;$/d' -e '/^            win\.titleVisibility = NSWindowTitleHidden;$/d' "$mac"
if [ "$(grep -c NSWindowStyleMaskFullSizeContentView "$mac")" != 1 ] || grep -q 'titlebarAppearsTransparent = YES\|NSWindowTitleHidden' "$mac"; then
  echo "vendor: the Mac window hides its title bar somewhere else now" >&2; exit 1
fi
cp "$root/pkg/paint/paint.c" "$new/pkg/ui/linux/paint.c"
cp "$root/pkg/paint/brush.h" "$new/pkg/ui/linux/brush.h"
sed -i -e '/"optional=wgpu_native",/d' -e 's|"linux/wgpu_linux.c", |"linux/wgpu_linux.c", "linux/paint.c", |' "$new/pkg/ui/package.blood"
sed -i '/^UI_LINUX_DEP_LIB("wgpu_native");$/d' "$new/pkg/ui/linux/wgpu_linux.c"
if grep -q wgpu_native "$new/pkg/ui/package.blood" "$new/pkg/ui/linux/wgpu_linux.c" || ! grep -q linux/paint.c "$new/pkg/ui/package.blood"; then
  echo "vendor: the toolkit asks for its graphics library somewhere else now" >&2; exit 1
fi
mac=$new/pkg/ui/mac
cp "$root/pkg/paint/brush.h" "$root/pkg/paint/paint_mac.h" "$root/pkg/paint/paint_mac.m" "$mac/"
sed -i 's|"mac/metal_mac.m", |"mac/metal_mac.m", "mac/paint_mac.m", |' "$new/pkg/ui/package.blood"
sed -i -e 's/^#import <QuartzCore\/CAMetalLayer.h>$/&\n#import "paint_mac.h"/' -e 's/\[CAMetalLayer \(layer\|class\)\]/[BloodPaintLayer \1]/' "$mac/shell_mac.m" "$mac/metal_mac.m"
sed -i -e '/^static id<MTLDevice> ui_default_device(void) {$/,/^}$/c\static id<MTLDevice> ui_default_device(void) { return blood_paint_device(); }' "$mac/metal_mac.m"
if grep -qE 'MTLCopyAllDevices\(|MTLCreateSystemDefaultDevice\(|\[CAMetalLayer ' "$mac/shell_mac.m" "$mac/metal_mac.m" ||
  [ "$(grep -c '\[BloodPaintLayer ' "$mac/shell_mac.m")" != 3 ] || ! grep -q mac/paint_mac.m "$new/pkg/ui/package.blood" ||
  [ "$(grep -c blood_paint_device "$mac/metal_mac.m")" != 1 ] || [ "$(grep -l paint_mac.h "$mac/shell_mac.m" "$mac/metal_mac.m" | wc -l)" != 2 ]; then
  echo "vendor: the Mac toolkit asks for Metal somewhere else now" >&2; exit 1
fi
rm -rf "$root/pkg/pkg"
mv "$new/pkg" "$root/pkg/pkg"
