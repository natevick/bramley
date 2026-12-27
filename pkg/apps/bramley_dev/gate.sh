#!/bin/bash
set -u
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../../spikes/window" || exit 1
. ./session.sh
rows=1000
case " $* " in *" --songs "*) rows=5000 ;; esac
sed "s/s\[7\] == 1000/s[7] == $rows/" measure.py >"$out/measure.py"
grep -q "s\[7\] == $rows " "$out/measure.py" || fail "measure.py no longer checks the last row"
start_weston
env LD_LIBRARY_PATH="$app_path" "$bin/bramley_dev" --gate "$@" >"$out/app.log" 2>&1 &
app=$!
pids="$pids $app"
wait_for_line "t=${WARM:-5} " 400
code=0
python3 "$out/measure.py" --pid "$app" --log "$out/app.log" --samples "$out/samples.txt" --limit "${LIMIT:-110}" >"$out/report.txt" || code=$?
head -1 "$out/app.log"
cat "$out/report.txt"
exit "$code"
