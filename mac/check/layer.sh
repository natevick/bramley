#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mac=$(cd "$here/../../pkg/pkg/ui/mac" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
libs="-framework AppKit -framework Metal -framework QuartzCore -framework CoreText -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon -framework CoreVideo -framework IOSurface"
xcrun clang -O2 -std=gnu2x -fobjc-arc -Wall -Wextra -I"$mac" "$here/layer.m" "$mac/metal_mac.m" "${PAINT:-$mac/paint_mac.m}" $libs -o "$out/layer"
"$out/layer"
