#!/bin/bash
set -u
unset PULSE_SERVER PULSE_SINK PULSE_SOURCE PULSE_COOKIE PULSE_RUNTIME_PATH PIPEWIRE_REMOTE DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
fail() { echo "GATE FAIL: $*"; exit 1; }

[ -f /.dockerenv ] || fail "this is not the container; run ./b pkg/drm/gate.sh from the repo root"
blood build drm.gate.main -o build/drm-gate >/dev/null || fail "the gate does not build"

dir=$(mktemp -d) || exit 1
chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir HOME=$dir PULSE_CLIENTCONFIG=$dir/client.conf
socket=$dir/native
printf 'autospawn = no\ndefault-server = unix:%s\n' "$socket" > "$dir/client.conf"
name_only_our_server_knows=bramley-gate-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')
sink=$name_only_our_server_knows
rate=48000
server='' capture='' meter=''
trap 'kill $capture $meter $server 2>/dev/null; wait 2>/dev/null; rm -rf "$dir"' EXIT

pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$socket auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=$rate channels=2" 2>"$dir/server.log" &
server=$!
ask() { pactl --server="unix:$socket" "$@"; }
for _ in $(seq 100); do ask info >/dev/null 2>&1 && break; sleep 0.05; done

kill -0 $server 2>/dev/null || { cat "$dir/server.log"; fail "our PulseAudio server is not running"; }
[ "$(ask list short sinks | cut -f2)" = "$sink" ] || fail "the server that answers is not the one this script started"
echo "INFO private server pid $server, its only sink is $sink"

mkfifo "$dir/samples"
./build/drm-gate --monitor $rate 2 < "$dir/samples" > "$dir/monitor.txt" 2> "$dir/listening" &
meter=$!
parec --server="unix:$socket" --device="$sink.monitor" --raw --format=float32le --rate=$rate --channels=2 --latency-msec=50 > "$dir/samples" &
capture=$!
for _ in $(seq 200); do [ -s "$dir/listening" ] && break; sleep 0.05; done
[ "$(cat "$dir/listening")" = listening ] || fail "nothing is measuring the monitor"

${GATE_WRAPPER:-} ./build/drm-gate --server "unix:$socket" --sink "$sink" --cdm /cdm/libwidevinecdm.so \
  --playlist pkg/drm/testdata/tears-audio-cbcs.m3u8 "$@" | tee "$dir/gate.txt"
code=${PIPESTATUS[0]}
sleep 0.5
kill $capture; wait $capture 2>/dev/null; capture=''
wait $meter; meter=''
monitor=$(cat "$dir/monitor.txt")
echo "MONITOR $monitor"
[ "$code" = 0 ] || fail "the gate binary exited $code"

content=$(sed -n 's/^CONTENT //p' "$dir/gate.txt")
awk -v monitor="$monitor" -v content="$content" '
  function read(text, into,  parts, pair, n, i) { n = split(text, parts, " "); for (i = 1; i <= n; i++) { split(parts[i], pair, "="); into[pair[1]] = pair[2] } }
  function check(ok, text) { print (ok ? "PASS " : "FAIL ") text; if (!ok) bad = 1 }
  BEGIN {
    read(monitor, m); read(content, c)
    off = m["span_ms"] - c["span_ms"]; if (off < 0) off = -off
    check(m["rms"] + 0 > 0.001, "monitor RMS " m["rms"] " (over 0.001)")
    check(m["span_ms"] + 0 >= 30000, "monitor heard sound for " m["span_ms"] / 1000 " s (at least 30)")
    check(m["first_ms"] + 0 >= 0 && m["gap_ms"] != "" && m["gap_ms"] + 0 <= 100, "longest gap after first sound " m["gap_ms"] " ms (at most 100)")
    check(off <= 100, "the monitor heard as much as was decoded, within " off " ms (at most 100)")
    exit bad
  }' || fail "the monitor's measurements are out of bounds"
echo "GATE PASS"
