#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../acceptance" && pwd)"
NAME="${1:?usage: run.sh NAME rust|blood short|soak|threads|search|memory|short,soak [smoke]}" APP="${2:?rust or blood}" KIND="${3:?short or soak}"
OUT="$ROOT/target/compare/$NAME"
BIN="$ROOT/target/compare/bin/$APP"
[ -e "$OUT" ] && { echo "refusing: $OUT exists" >&2; exit 2; }
[ -x "$BIN/bramley" ] || { echo "refusing: no program in $BIN" >&2; exit 2; }
exec 9>"/run/user/$(id -u)/bramley-gpu-session.lock"
flock -n 9 || { echo "refusing: another session holds the lock" >&2; exit 2; }
export BRAMLEY_GPU_LOCK_HELD=1 TMPDIR="$ROOT/target/tmp"
mkdir -p "$TMPDIR"
trap 'python3 -I "$ROOT/scripts/acceptance/drive.py" --cleanup "$NAME"' EXIT
python3 -I "$ROOT/scripts/acceptance/gate.py" --preflight >&2
python3 -I "$ROOT/scripts/acceptance/gate.py" --host-calm >&2
cd "$ROOT"
sg render -c "LD_LIBRARY_PATH='$BIN' python3 -I '$HERE/measure.py' '$OUT' '$BIN/bramley' '$KIND' ${4:-}"
