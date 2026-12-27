#!/bin/bash
set -u
cd "$(dirname "$0")" || exit 1
. ./session.sh
start_weston
env LD_LIBRARY_PATH="$app_path" ${APP_ENV:-} "$bin/window" "$@" >"$out/app.log" 2>&1 &
app=$!
pids="$pids $app"
wait_for_line "t=${WARM:-5} " 400
(cd "$out" && weston-screenshooter >shot.log 2>&1 && mv wayland-screenshot-*.png live.png) || true
code=0
python3 measure.py --pid "$app" --log "$out/app.log" --samples "$out/samples.txt" --limit "${LIMIT:-110}" >"$out/report.txt" || code=$?
grep -E "GL renderer|Using.*renderer" "$out/weston.log" | sed 's/^/weston: /'
cat "$out/report.txt"
exit "$code"
