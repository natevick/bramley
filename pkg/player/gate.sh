#!/bin/bash
set -u
unset PULSE_SERVER PULSE_SINK PULSE_SOURCE PULSE_COOKIE PULSE_RUNTIME_PATH PIPEWIRE_REMOTE DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
fail() { echo "PLAYER GATE FAIL: $*"; exit 1; }

[ -f /.dockerenv ] || fail "this is not the container; run ./b pkg/player/gate.sh from the repo root"
license='https://proxy.uat.widevine.com/proxy?video_id=2015_tears&provider=widevine_test'
case ${1:-} in
  '') ;;
  --sabotage-license) license='http://127.0.0.1:9/none' ;;
  *) fail "usage: gate.sh [--sabotage-license]" ;;
esac
blood build player.gate.main -o build/player-gate >/dev/null || fail "the gate does not build"
blood build drm.gate.main -o build/drm-gate >/dev/null || fail "the meter does not build"

dir=$(mktemp -d) || exit 1
chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir HOME=$dir PULSE_CLIENTCONFIG=$dir/client.conf
socket=$dir/native
printf 'autospawn = no\ndefault-server = unix:%s\n' "$socket" > "$dir/client.conf"
sink=bramley-player-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')
rate=48000
server='' web='' capture='' meter=''
trap 'kill $capture $meter $web $server 2>/dev/null; wait 2>/dev/null; rm -rf "$dir"' EXIT

pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$socket auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=$rate channels=2" 2>"$dir/server.log" &
server=$!
ask() { pactl --server="unix:$socket" "$@"; }
for _ in $(seq 100); do ask info >/dev/null 2>&1 && break; sleep 0.05; done
kill -0 $server 2>/dev/null || { cat "$dir/server.log"; fail "our PulseAudio server is not running"; }
[ "$(ask list short sinks | cut -f2)" = "$sink" ] || fail "the server that answers is not the one this script started"

mkdir "$dir/web"
python3 -I -u -m http.server --bind 127.0.0.1 --directory "$dir/web" 0 > "$dir/web.txt" 2> "$dir/requests" &
web=$!
for _ in $(seq 100); do port=$(sed -n 's/.* port \([0-9]*\) .*/\1/p' "$dir/web.txt"); [ -n "$port" ] && break; sleep 0.05; done
[ -n "$port" ] || fail "the loopback server did not start"
cp pkg/drm/testdata/tears-audio-cbcs.m3u8 "$dir/web/"
python3 -I - "$dir/web/fake-musickit.js" "http://127.0.0.1:$port" "$license" <<'P'
import sys
out, base, license = sys.argv[1:]
text = open("pkg/player/gate/fake-musickit.js").read()
open(out, "w").write(text.replace("BASE", base).replace("LICENSE_URL", license))
P

mkfifo "$dir/samples"
./build/drm-gate --monitor $rate 2 < "$dir/samples" > "$dir/monitor.txt" 2> "$dir/listening" &
meter=$!
parec --server="unix:$socket" --device="$sink.monitor" --raw --format=float32le --rate=$rate --channels=2 --latency-msec=50 > "$dir/samples" &
capture=$!
for _ in $(seq 200); do [ -s "$dir/listening" ] && break; sleep 0.05; done
[ "$(cat "$dir/listening")" = listening ] || fail "nothing is measuring the monitor"

./build/player-gate --musickit "http://127.0.0.1:$port/fake-musickit.js" --cdm /cdm/libwidevinecdm.so --sink "$sink"
code=$?
sleep 0.5
kill $capture; wait $capture 2>/dev/null; capture=''
wait $meter; meter=''
echo "MONITOR $(cat "$dir/monitor.txt")"
grep -c 'GET /fake-musickit.js HTTP' "$dir/requests" | sed 's/^/INFO script requests: /'
grep -q 'gate-user-token\|not-a-real-signature' "$dir/requests" && fail "a token reached a URL"
[ "$code" = 0 ] || fail "the player check exited $code"
python3 -I - "$dir/monitor.txt" <<'P' || fail "the sink did not hear what the player reported"
import sys
m = {k: float(v) for k, v in (p.split("=") for p in open(sys.argv[1]).read().split())}
ok = m["rms"] > 0.001 and 33000 < m["span_ms"] < 38000 and 1900 < m["gap_ms"] < 2600
print(("PASS" if ok else "FAIL") + f" the null sink heard {m['span_ms'] / 1000:.2f} s, RMS {m['rms']:.4f}, one pause of {m['gap_ms'] / 1000:.2f} s")
sys.exit(not ok)
P
echo "PLAYER GATE PASS"
