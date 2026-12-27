#!/bin/bash
set -u
cd "$(dirname "$0")" || exit 1
. ./session.sh
playlist=../../pkg/drm/testdata/tears-audio-cbcs.m3u8
rate=48000

meter_libs=$XDG_RUNTIME_DIR/meter-libs
copy_libs "$meter_libs"
export PULSE_CLIENTCONFIG=$XDG_RUNTIME_DIR/client.conf
socket=$XDG_RUNTIME_DIR/native
printf 'autospawn = no\ndefault-server = unix:%s\n' "$socket" >"$PULSE_CLIENTCONFIG"
sink=bramley-gate-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')
HOME=$XDG_RUNTIME_DIR LD_LIBRARY_PATH=$server_libs pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$socket auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=$rate channels=2" 2>"$out/pulse.log" &
server=$!
pids="$pids $server"
ask() { pactl --server="unix:$socket" "$@"; }
for _ in $(seq 100); do ask info >/dev/null 2>&1 && break; sleep 0.05; done
kill -0 "$server" 2>/dev/null || { cat "$out/pulse.log"; fail "our PulseAudio server is not running"; }
[ "$(ask list short sinks | cut -f2)" = "$sink" ] || fail "the server that answers is not the one this script started"

listen() {
  mkfifo "$XDG_RUNTIME_DIR/$1"
  LD_LIBRARY_PATH=$meter_libs "$bin/drm-gate" --monitor $rate 2 <"$XDG_RUNTIME_DIR/$1" >"$out/$1.txt" 2>"$out/$1.listening" &
  meter=$!
  LD_LIBRARY_PATH=$meter_libs parec --server="unix:$socket" --device="$sink.monitor" --raw --format=float32le --rate=$rate --channels=2 --latency-msec=50 >"$XDG_RUNTIME_DIR/$1" &
  capture=$!
  pids="$pids $meter $capture"
  for _ in $(seq 200); do [ ! -s "$out/$1.listening" ] || break; sleep 0.05; done
  [ "$(cat "$out/$1.listening")" = listening ] || fail "nothing is measuring the monitor"
}
hush() {
  kill "$1"
  wait "$1" 2>/dev/null
  wait "$2"
}

start_weston
listen whole
whole_meter=$meter whole_capture=$capture
cp /cdm/libwidevinecdm.so "$XDG_RUNTIME_DIR/"
env LD_LIBRARY_PATH="$app_path" ${APP_ENV:-} "$bin/${APP:-combined}" --server "unix:$socket" --sink "$sink" --cdm "$XDG_RUNTIME_DIR/libwidevinecdm.so" --playlist $playlist "$@" >"$out/app.log" 2>&1 &
app=$!
pids="$pids $app"
wait_for_line "DECRYPTED SOUND PLAYING" 400
listen during
code=0
python3 measure.py --pid "$app" --log "$out/app.log" --samples "$out/samples.txt" --limit "${LIMIT:-200}" --slowest-frame 100 >"$out/report.txt" || code=1
grep -oE '/[^ ]*/(libwgpu_native|libcurl|libvulkan_)[^ ]*' "/proc/$app/maps" | sort -u | sed 's/^/LOADED /' >"$out/loaded.txt"
hush "$capture" "$meter"
app_code=0
wait "$app" || app_code=$?
sleep 0.5
hush "$whole_capture" "$whole_meter"

grep -E "GL renderer" "$out/weston.log" | sed 's/^/weston: /'
cat "$out/report.txt"
echo
cat "$out/loaded.txt"
grep -E "^(ONE DRIVER|TRIM|DECRYPTED|SABOTAGE|MUSICKIT|CONTENT|INFO|PASS|FAIL)" "$out/app.log"
echo "MONITOR whole $(cat "$out/whole.txt")"
echo "MONITOR while measured $(cat "$out/during.txt")"
awk -v whole="$(cat "$out/whole.txt")" -v during="$(cat "$out/during.txt")" -v content="$(sed -n 's/^CONTENT //p' "$out/app.log")" '
  function read(text, into,  parts, pair, n, i) { n = split(text, parts, " "); for (i = 1; i <= n; i++) { split(parts[i], pair, "="); into[pair[1]] = pair[2] } }
  function check(ok, text) { print (ok ? "PASS " : "FAIL ") text; if (!ok) bad = 1 }
  BEGIN {
    read(whole, w); read(during, d); read(content, c)
    off = w["span_ms"] - c["span_ms"]; if (off < 0) off = -off
    check(d["rms"] + 0 > 0.001, "decrypted sound while measured: monitor RMS " d["rms"] " (over 0.001)")
    check(d["span_ms"] + 0 >= 60000, "decrypted sound while measured: " d["span_ms"] / 1000 " s (at least 60)")
    check(d["first_ms"] + 0 >= 0 && d["first_ms"] + 0 <= 100 && d["gap_ms"] != "" && d["gap_ms"] + 0 <= 100, "decrypted sound while measured: longest gap " d["gap_ms"] " ms, first sound at " d["first_ms"] " ms (each at most 100)")
    check(w["gap_ms"] != "" && w["gap_ms"] + 0 <= 100, "whole run: longest gap after first sound " w["gap_ms"] " ms (at most 100)")
    check(c["span_ms"] + 0 > 0 && off <= 100, "whole run: the monitor heard as much as was decoded, within " off " ms (at most 100)")
    exit bad
  }' || code=1
[ "$app_code" = 0 ] || { echo "FAIL the app exited $app_code"; code=1; }
[ "$code" = 0 ] || fail "see the FAIL lines above"
echo "GATE PASS"
