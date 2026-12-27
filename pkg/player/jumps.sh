#!/bin/bash
set -u
unset PULSE_SERVER PULSE_SINK PULSE_SOURCE PULSE_COOKIE PULSE_RUNTIME_PATH PIPEWIRE_REMOTE DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
fail() { echo "JUMPS FAIL: $*"; exit 1; }

[ -f /.dockerenv ] || fail "this is not the container; run ./b pkg/player/jumps.sh from the repo root"
mode=${1:-}
case $mode in
  plausible | starved | boundary | sweep) ;;
  *) fail "usage: jumps.sh plausible|starved|boundary|sweep [seed]" ;;
esac
seed=${2:-1}
blood build player.gate.main -o build/player-jumps >/dev/null || fail "the driver does not build"

dir=$(mktemp -d) || exit 1
chmod 700 "$dir"
export XDG_RUNTIME_DIR=$dir HOME=$dir PULSE_CLIENTCONFIG=$dir/client.conf
socket=$dir/native
printf 'autospawn = no\ndefault-server = unix:%s\n' "$socket" > "$dir/client.conf"
sink=bramley-jumps-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')
server='' web=''
trap 'kill $web $server 2>/dev/null; wait 2>/dev/null; rm -rf "$dir"' EXIT
pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$socket auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=48000 channels=2" 2>"$dir/server.log" &
server=$!
for _ in $(seq 100); do pactl --server="unix:$socket" info >/dev/null 2>&1 && break; sleep 0.05; done
[ "$(pactl --server="unix:$socket" list short sinks | cut -f2)" = "$sink" ] || fail "the server that answers is not the one this script started"

mkdir "$dir/web"
cp pkg/drm/testdata/tears-audio-cbcs.m3u8 "$dir/web/"
[ -s build/tears.mp4 ] || { curl -sSfo build/tears.part "$(grep -m1 '^https' pkg/drm/testdata/tears-audio-cbcs.m3u8)" && mv build/tears.part build/tears.mp4; } || fail "the test stream did not download"
ln -s "$PWD/build/tears.mp4" "$dir/web/tears.mp4"
python3 -I -u pkg/player/gate/slow.py "$dir/web" > "$dir/port" &
web=$!
for _ in $(seq 100); do [ -s "$dir/port" ] && break; sleep 0.05; done
[ -s "$dir/port" ] || fail "the loopback server did not start"

rm -rf "build/jumps-$mode"
mkdir -p "build/jumps-$mode"
python3 -I pkg/player/gate/jumps.py "$mode" "$seed" "http://127.0.0.1:$(cat "$dir/port")" "$dir/web" "$sink" "build/jumps-$mode" || fail "$mode"
echo "JUMPS PASS $mode"
