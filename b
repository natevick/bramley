#!/bin/sh
# ./b CMD...: run CMD in the toolchain container, with this repo at /w.
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$root/.cache/home"
cdm=/opt/google/chrome/WidevineCdm/_platform_specific/linux_x64
[ -d "$cdm" ] && set -- -v "$cdm:/cdm:ro" bramley-blood "$@" || set -- bramley-blood "$@"
[ -d "${BRAMLEY_RUST:-}" ] && set -- -v "$BRAMLEY_RUST:/rust:ro" "$@"
exec docker run --rm --init --network host ${B_DOCKER:-} --label bramley-blood -e HOME=/h \
  -v "$root/.cache/home:/h" -v "$root:/w" \
  -w "/w/${B_DIR:-}" "$@"
