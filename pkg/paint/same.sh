#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ui=$(cd "$here/../pkg/ui" && pwd)
cmp "$here/paint.c" "$ui/linux/paint.c" || { echo "the toolkit holds an older paint.c: run spikes/window/vendor.sh"; exit 1; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
libs="wayland-client xkbcommon xcb xcb-randr freetype2 harfbuzz fontconfig dbus-1"
flags="-std=c23 -O2 -Wall -Wextra -DUI_LINUX_HAS_WGPU=1 -I/opt/wgpu-native/include -I$ui/linux -I$ui/linux/protocols $(pkg-config --cflags $libs)"
units="$here/same.c $ui/linux/wayland_stubs.c $ui/linux/shell_linux.c $ui/linux/wgpu_linux.c $ui/linux/text_linux.c $ui/linux/a11y_linux.c $ui/linux/protocols_linux.c"
clang-19 $flags $units $(pkg-config --libs $libs) -L/opt/wgpu-native/lib -Wl,-rpath,/opt/wgpu-native/lib -lwgpu_native -lm -lpthread -ldl -o "$out/theirs" &
one=$!
clang-19 $flags ${EXTRA:-} -c -std=gnu11 "${PAINT:-$here/paint.c}" -o "$out/paint.o"
clang-19 $flags $units "$out/paint.o" $(pkg-config --libs $libs) ${EXTRA:-} -lm -lpthread -ldl -o "$out/ours"
wait $one
export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json
"$out/theirs" "$out/want" & one=$!
"$out/ours" "$out/got"
wait $one
[ -z "${KEEP:-}" ] || cp "$out/want" "$out/got" "$KEEP"
"$out/ours" "$out/want" "$out/got"
