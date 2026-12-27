#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ui=$root/pkg/pkg/ui
real=${REAL:?the folder with the toolkit\'s own metal_mac.m}
for f in brush.h paint_mac.h paint_mac.m; do
  cmp "$root/pkg/paint/$f" "$ui/mac/$f" || { echo "the toolkit holds an older $f: run spikes/window/vendor.sh"; exit 1; }
done
grep -q MTLCreateSystemDefaultDevice "$real/metal_mac.m" || { echo "$real/metal_mac.m does not draw with Metal"; exit 1; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
libs="-framework AppKit -framework Metal -framework QuartzCore -framework CoreText -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon -framework CoreVideo -framework IOSurface"
flags="-O2 -std=gnu2x -fobjc-arc -Wall -Wextra"
same="-x objective-c -I$here/same -I$ui/mac $root/pkg/paint/same.c"
xcrun clang $flags -I"$ui/mac" "$real/metal_mac.m" $same $libs -o "$out/theirs" &
one=$!
xcrun clang $flags ${EXTRA:-} "$ui/mac/metal_mac.m" "${PAINT:-$ui/mac/paint_mac.m}" $same $libs -o "$out/ours"
wait $one
"$out/theirs" "$out/want" & one=$!
"$out/ours" "$out/got"
wait $one
[ -z "${KEEP:-}" ] || cp "$out/want" "$out/got" "$KEEP"
"$out/ours" "$out/want" "$out/got"
