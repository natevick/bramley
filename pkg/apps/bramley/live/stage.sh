named=bramley-named-$(od -An -N4 -tx4 /dev/urandom | tr -d ' ')
decoy=bramley-decoy
. "$tools/apple.sh"

unset PULSE_SINK
export PULSE_SERVER=unix:$XDG_RUNTIME_DIR/native PULSE_CLIENTCONFIG=$HOME/pulse.conf
printf 'autospawn = no\n' >"$PULSE_CLIENTCONFIG"
null_sink() { echo "module-null-sink sink_name=$1 format=float32le rate=48000 channels=2"; }
pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$XDG_RUNTIME_DIR/native auth-anonymous=1 auth-cookie-enabled=0" \
  -L "$(null_sink $decoy)" -L "$(null_sink "$named")" >"$out/pulse.log" 2>&1 &
pids="$pids $!"
for _ in $(seq 100); do pactl info >/dev/null 2>&1 && break; sleep 0.1; done
pactl set-default-sink $decoy
[ "$(pactl list short sinks | cut -f2 | sort | xargs)" = "$decoy $named" ] || fail "not our PulseAudio server"
[ "$(pactl get-default-sink)" = $decoy ] || fail "the decoy is not the default"

format="--raw --format=float32le --rate=48000 --channels=2 --latency-msec=50"
listen() {
  mkfifo "$HOME/$1.pipe"
  python3 -I "$tools/ear.py" "$HOME/$1.levels" <"$HOME/$1.pipe" &
  pids="$pids $!"
  parec --device="$2.monitor" $format >"$HOME/$1.pipe" &
  pids="$pids $!"
  for _ in $(seq 100); do [ -s "$HOME/$1.levels" ] && return; sleep 0.05; done
  fail "nothing is measuring $2"
}
listen named "$named"
listen decoy $decoy
clock() { date +%s%N; }
ear() { heard=$(python3 -I "$tools/heard.py" "$HOME/$1.levels" "$2" "$3" "$4"); }
tone() { python3 -I -c 'import array,sys; sys.stdout.buffer.write(array.array("f", ([0.2]*200+[-0.2]*200)*240).tobytes())'; }
at=$(clock)
tone | pacat --playback $format
ear decoy "$((at + 300000000))" "$((at + 800000000))" sound; say $? "the decoy's meter works and the decoy is the default: $heard"
sleep 0.5
born=$(clock)

for_a_while() { local from; from=$(clock); sleep "$1"; ear named "$from" "$(clock)" "$2"; }
past() { local n; for _ in $(seq 200); do n=$(key position); awk -v n="$n" -v t="$1" 'BEGIN{exit !(n+0 > t)}' && return; sleep 0.1; done; return 1; }
under() { awk -v n="$(key position)" -v t="$1" 'BEGIN{exit !(n != "null" && n+0 < t)}'; }
pss() { awk '/^Pss:/{print $2/1024}' /proc/"$app"/smaps_rollup; }
streams() { pactl list short sink-inputs | wc -l; }
pinned() {
  local stream
  stream=$(pactl list short sink-inputs | cut -f1)
  [[ $stream =~ ^[0-9]+$ ]]; say $? "$1: there is one stream"
  ! pactl move-sink-input "$stream" $decoy 2>/dev/null; say $? "$1: the server refuses to move the stream to the default output"
  for_a_while 1.5 sound; say $? "$1: the named output hears the song: $heard"
  ear decoy "$born" "$(clock)" silence; say $? "$1: the default output hears nothing: $heard"
}
sign_in() {
  mkdir -p -m 700 "$XDG_CACHE_HOME/bramley"
  printf '{"token":"x.eyJpc3MiOiJHQVRFVEVBTSJ9.not-a-real-signature","exp":%s}' $(($(date +%s) + 8640000)) >"$XDG_CACHE_HOME/bramley/developer-token.json"
  echo gate-user-token-not-real >"$BRAMLEY_CONFIG_DIR/music-user-token"
  rm -f "$status"
}
serve 60
export no_proxy=127.0.0.1,cdn.jsdelivr.net,proxy.uat.widevine.com,storage.googleapis.com
mkdir "$HOME/web"
python3 -I -u -m http.server --bind 127.0.0.1 --directory "$HOME/web" 0 >"$HOME/web.txt" 2>"$HOME/web.log" &
pids="$pids $!"
for _ in $(seq 100); do web=$(sed -n 's/.* port \([0-9]*\) .*/\1/p' "$HOME/web.txt"); [ -n "$web" ] && break; sleep 0.05; done
page "$HOME/web" "http://127.0.0.1:$web"
page "$HOME/cdn" https://js-cdn.music.apple.com/musickit/v3
begin() {
  start "$bin/bramley_dev" --api-base "$base" --musickit "http://127.0.0.1:$web/musickit.js"
  above framesPainted 0 && until_is banner null; say $? "$1: signed in"
}
