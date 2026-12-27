#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
BIN="${1:?usage: build.sh --check | <folder for the binaries>}"
NAMES=(bramley-sabotage bramley-dev bramley)
declare -A PACKAGE=([bramley]=bramley [bramley-dev]=bramley_dev [bramley-sabotage]=bramley_sabotage)
declare -A MARKER=([bramley]=bramley-linked:engine [bramley-dev]=bramley-unshipped-feature:app/dev [bramley-sabotage]=bramley-unshipped-feature:app/gate-sabotage)
CDM=/opt/google/chrome/WidevineCdm/_platform_specific/linux_x64/libwidevinecdm.so
TOKENS="$HOME/.config/bramley"
PROBLEMS=0
problem() { echo "refusing: $*" >&2; PROBLEMS=$((PROBLEMS + 1)); }

check() {
  local tool name entry image
  for tool in docker weston pw-dump pw-cli wpctl gdbus bwrap slirp4netns nsenter sg flock strings ldd git python3; do
    command -v "$tool" >/dev/null || problem "$tool is not installed"
  done
  image="$(docker image inspect --format '{{.Id}}' bramley-blood 2>/dev/null || true)"
  [ -n "$image" ] || problem "the container image is missing; run: docker build -t bramley-blood $REPO/toolchain"
  [ -d "$REPO/pkg/pkg/ui" ] || problem "$REPO/pkg/pkg is missing; run: sh $REPO/spikes/window/vendor.sh PATH-TO-BLOOD-SOURCE"
  [ -f "$CDM" ] || problem "$CDM is missing; install Google Chrome"
  for name in developer-token music-user-token; do
    [ -s "$TOKENS/$name" ] || problem "$TOKENS/$name is missing; the run needs a signed-in Apple Music account"
  done
  for name in "${NAMES[@]}"; do
    entry="$REPO/pkg/apps/${PACKAGE[$name]}/main.blood"
    if [ ! -f "$entry" ]; then
      problem "$name cannot be built: $entry is missing"
    elif ! grep -rqF --include='*.blood' --include='*.c' --include='*.cc' --exclude='*_tests.blood' --exclude-dir=pkg "${MARKER[$name]}" "$REPO"/pkg/*; then
      problem "$name cannot be built: no source under $REPO/pkg carries the marker ${MARKER[$name]}"
    fi
  done
  [ "$PROBLEMS" -eq 0 ] || exit 2
  echo "ready: every binary has its source and every tool is here"
}

if [ "$BIN" = --check ]; then
  check
  exit 0
fi

mkdir -p "$BIN" "$REPO/pkg/build"
BIN="$(cd "$BIN" && pwd)"
B_DIR=pkg "$REPO/b" blood pkg fetch >/dev/null
for name in "${NAMES[@]}"; do
  B_DIR=pkg "$REPO/b" blood build "${PACKAGE[$name]}.main" --release -o "build/acceptance-$name" >/dev/null
  cp "$REPO/pkg/build/acceptance-$name" "$BIN/$name"
done
for name in "${NAMES[@]}"; do
  UNFOUND="$(ldd "$BIN/$name" | awk '/not found/ { print $1 }' | sort -u)"
  [ -z "$UNFOUND" ] || { echo "refusing: $name needs libraries this machine lacks:" $UNFOUND >&2; exit 2; }
done
