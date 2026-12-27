#!/bin/bash
set -u
unset PULSE_SERVER PULSE_SINK PULSE_SOURCE PULSE_COOKIE PULSE_RUNTIME_PATH PIPEWIRE_REMOTE DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
fail() { echo "PLAY FAIL: $*"; exit 1; }

[ -f /.dockerenv ] || fail "this is not the container; run ./b pkg/engine/play.sh angel|cbcs|tracks|pause-seek from the repo root"
which=${1:-}
shift
case $which in
  angel) set -- --max-seconds 70 "$@" ;;
  cbcs) set -- --manifest-file pkg/drm/testdata/tears-audio-cbcs.m3u8 --lic 'https://proxy.uat.widevine.com/proxy?video_id=2015_tears&provider=widevine_test' --max-seconds 40 "$@" ;;
  tracks) set -- --tracks 10 --track-seconds 20 --max-seconds 400 "$@" ;;
  pause-seek) set -- --scenario pause-seek --max-seconds 70 "$@" ;;
  *) fail "usage: play.sh angel|cbcs|tracks|pause-seek [play flags]" ;;
esac
if [ -z "${PLAY_BUILT:-}" ]; then
  blood build engine.play.main -o build/play >/dev/null || fail "play does not build"
  blood build drm.gate.main -o build/drm-gate >/dev/null || fail "the meter does not build"
fi

dir=$(mktemp -d) || exit 1
chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir HOME=$dir PULSE_CLIENTCONFIG=$dir/client.conf
socket=$dir/native
printf 'autospawn = no\ndefault-server = unix:%s\n' "$socket" > "$dir/client.conf"
sink=bramley-play-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')
rate=48000
server='' capture='' meter='' player=''
trap 'kill $player $capture $meter $server 2>/dev/null; wait 2>/dev/null; rm -rf "$dir"' EXIT

pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$socket auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=$rate channels=2" 2>"$dir/server.log" &
server=$!
ask() { pactl --server="unix:$socket" "$@"; }
for _ in $(seq 100); do ask info >/dev/null 2>&1 && break; sleep 0.05; done
kill -0 $server 2>/dev/null || { cat "$dir/server.log"; fail "our PulseAudio server is not running"; }
[ "$(ask list short sinks | cut -f2)" = "$sink" ] || fail "the server that answers is not the one this script started"

mkfifo "$dir/samples"
./build/drm-gate --monitor $rate 2 < "$dir/samples" > "$dir/monitor.txt" 2> "$dir/listening" &
meter=$!
parec --server="unix:$socket" --device="$sink.monitor" --raw --format=float32le --rate=$rate --channels=2 --latency-msec=50 > "$dir/samples" &
capture=$!
for _ in $(seq 200); do [ -s "$dir/listening" ] && break; sleep 0.05; done
[ "$(cat "$dir/listening")" = listening ] || fail "nothing is measuring the monitor"

: > "$dir/inputs"
${PLAY_WRAPPER:-} ./build/play --no-loop --cdm /cdm/libwidevinecdm.so --output-device "$sink" --status "$dir/status.json" "$@" &
player=$!
for _ in $(seq 20); do sleep 1; kill -0 $player 2>/dev/null || break; done
wanted=$(ask list short sinks | cut -f1)
ask list short sink-inputs | awk -v wanted="$wanted" '{ print wanted, $2 }' > "$dir/inputs"
wait $player
code=$?
player=''
sleep 0.5
kill $capture; wait $capture 2>/dev/null; capture=''
wait $meter; meter=''
echo "MONITOR $(cat "$dir/monitor.txt")"
[ -s "$dir/status.json" ] || fail "play exited $code and wrote no status"
[ -n "${PLAY_KEEP_STATUS:-}" ] && cp "$dir/status.json" "$PLAY_KEEP_STATUS"
python3 -I pkg/engine/play_check.py "$which" "$dir/status.json" "$dir/monitor.txt" "$dir/inputs" || fail "a check failed (play exited $code)"
[ "$code" = 0 ] || fail "play exited $code"
echo "PLAY PASS $which"
