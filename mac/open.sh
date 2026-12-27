#!/bin/sh
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$(cd "$SRC/.." && pwd)"
APP="$BASE/out/app/Bramley.app"
mkdir -p "$BASE/run/config" "$BASE/run/cache" "$BASE/run/data"
export BRAMLEY_CONFIG_DIR="$BASE/run/config" XDG_CACHE_HOME="$BASE/run/cache" XDG_DATA_HOME="$BASE/run/data"
if [ "$#" -gt 0 ]; then exec "$APP/Contents/MacOS/bramley" "$@"; fi
open -n --env BRAMLEY_CONFIG_DIR="$BRAMLEY_CONFIG_DIR" --env XDG_CACHE_HOME="$XDG_CACHE_HOME" --env XDG_DATA_HOME="$XDG_DATA_HOME" --stdout "$BASE/run/out.txt" --stderr "$BASE/run/err.txt" "$APP" --args --status "$BASE/run/status.json"
