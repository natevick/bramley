. "$tools/apple.sh"
harness=../../acceptance/scripts
sink=bramley_hooks_null
good=x.eyJpc3MiOiJHQVRFVEVBTSJ9.not-a-real-signature
bad_sign=x.eyJpc3MiOiJHQVRFVEVBTSJ9.erutangis-laer-a-ton

for program in bramley:0 bramley_dev:1 bramley_sabotage:1; do
  "$harness/check-shipped-features.sh" "$bin/${program%:*}" >"$out/said" 2>&1; [ $? = "${program#*:}" ]; say $? "check-shipped-features on ${program%:*}: $(tr -s '\n ' ' ' <"$out/said")"
done
holds() { [ "$(strings -a "$bin/$1" | grep -E '^bramley-(linked|unshipped-feature):' | sort -u | xargs)" = "$2" ]; say $? "$1 carries only: $2"; }
holds bramley bramley-linked:engine
holds bramley_dev "bramley-linked:engine bramley-unshipped-feature:app/dev"
holds bramley_sabotage "bramley-linked:engine bramley-unshipped-feature:app/gate-sabotage"
grep -aqE -e '--(screenshot|developer-token-url|scroll-end)|BRAMLEY_GATE|bramley_(snap|gate)' "$bin/bramley"; [ $? = 1 ]; say $? "the shipped program has no trace of the harness flags"
for flag in --screenshot --after --route --search --scroll-end --developer-token-url; do
  code 1 $flag x && grep -q "unknown argument $flag" "$out/said"; say $? "the shipped program does not know $flag"
done
for url in http://example.com/developer-token.json http://localhost:9/developer-token.json http://127.0.0.1:80@example.com/developer-token.json; do
  timeout 5 env LD_LIBRARY_PATH="$app_path" "$bin/bramley_dev" --developer-token-url $url >"$out/said" 2>&1; [ $? = 64 ]; say $? "the dev program refuses the token address $url"
done

export PULSE_SERVER=unix:$XDG_RUNTIME_DIR/native PULSE_CLIENTCONFIG=$HOME/pulse.conf PULSE_SINK=$sink
printf 'autospawn = no\n' >"$PULSE_CLIENTCONFIG"
pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --log-target=stderr \
  -L "module-native-protocol-unix socket=$XDG_RUNTIME_DIR/native auth-anonymous=1 auth-cookie-enabled=0" \
  -L "module-null-sink sink_name=$sink format=float32le rate=48000 channels=2" >"$out/pulse.log" 2>&1 &
pids="$pids $!"
for _ in $(seq 100); do pactl info >/dev/null 2>&1 && break; sleep 0.1; done
[ "$(pactl list short sinks | cut -f2 | xargs)" = $sink ] || fail "not our PulseAudio server"

serve 60
export no_proxy=127.0.0.1,cdn.jsdelivr.net,proxy.uat.widevine.com,storage.googleapis.com
page "$HOME/cdn" https://js-cdn.music.apple.com/musickit/v3
sed -i 's|async configure(options) {|&\n      if (options.developerToken.endsWith("erutangis-laer-a-ton")) m.api.music = async () => { throw Object.assign(new Error("Unauthorized"), { errorCode: "UNAUTHORIZED_ERROR", data: { status: 401 } }); };|' "$HOME/cdn/musickit.js"
grep -q Unauthorized "$HOME/cdn/musickit.js" || fail "the fake script takes any developer token"
stand_in
start_weston
export WAYLAND_DISPLAY=$XDG_RUNTIME_DIR/gate3
unset DISPLAY
home=$HOME

enter() {
  local user=${2-gate-user-token-not-real}
  name=$1 bad=0 app=
  out=$out/$name status=$home/$name.json picture=$out/$name.png
  mkdir -p "$out"
  export XDG_RUNTIME_DIR=$home/$name-run BRAMLEY_CONFIG_DIR=$home/$name-config BRAMLEY_KEYRING_SERVICE=bramley-gate-$name
  export XDG_CACHE_HOME=$BRAMLEY_CONFIG_DIR/cache XDG_STATE_HOME=$BRAMLEY_CONFIG_DIR/state
  mkdir -m 700 "$XDG_RUNTIME_DIR" "$BRAMLEY_CONFIG_DIR"
  echo $good >"$BRAMLEY_CONFIG_DIR/developer-token"
  [ -z "$user" ] || echo "$user" >"$BRAMLEY_CONFIG_DIR/music-user-token"
}
launch() {
  program=$1
  shift
  began=$(date +%s%N)
  env LD_LIBRARY_PATH="$app_path" "$bin/$program" --status "$status" "$@" >"$out/app.log" 2>&1 &
  app=$!
}
cli() { timeout 20 env LD_LIBRARY_PATH="$app_path" "$bin/$program" "$@"; }
age() { echo $((($(date +%s%N) - began) / 1000000)); }
shows() { local n; for _ in $(seq "$1"); do n=$(key "$2"); awk -v a="$n" -v b="$3" 'BEGIN{exit !(a+0 >= b)}' && return; sleep 0.1; done; return 1; }
leave() {
  kill -TERM "$app"
  wait "$app"; say $? "$name: SIGTERM ends it cleanly"
}
pictured() {
  local ended
  wait "$app"; local left=$?
  ended=$(age)
  [ $left = 0 ] && [ "$ended" -ge "$1" ] && [ "$ended" -lt $(($1 + 5000)) ]; say $? "$name: it ended by itself, exit $left after $ended ms, asked for $1"
  [ "$(file -b "$picture" | grep -o '^PNG image data, [0-9]* x [0-9]*')" = "PNG image data, 1100 x 800" ]; say $? "$name: $(file -b "$picture")"
  covers=$(python3 "$tools/red.py" "$picture")
}
dirty() { awk '/^Private_Dirty:/{print int($2/1024+0.5)}' /proc/"$app"/smaps_rollup; }
held() { awk -v want="[anon:bramley-gate-$1]" '/^[0-9a-f]+-/{on=index($0,want)>0} on&&/^Private_Dirty:/{n+=$2} END{print n/1024}' /proc/"$app"/smaps; }

home_playing() {
  enter home-playing
  launch bramley_dev --screenshot "$picture" --after 45
  shows 300 texturesUploaded 50; say $? "$name: $(key texturesUploaded) covers in $(age) ms"
  code 0 play 1001 && until_is itemId 1001 && shows 100 position 1; say $? "$name: 1001 is $(key state) at $(key position) s"
  pictured 45000
  [ "$covers" -gt 20000 ]; say $? "$name: the picture shows covers, $covers pixels"
}
search() {
  enter search
  launch bramley_dev --screenshot "$picture" --route search --search "paranoid android" --after 10
  until_is route Search && shows 80 search.results 1; say $? "$name: Search has $(key search.results) results in $(age) ms"
  grep -q "search$" "$HOME/shop.log"; say $? "$name: the search was asked for"
  pictured 10000
}
playlist() {
  enter playlist
  launch bramley_dev --screenshot "$picture" --route playlist:p.7 --scroll-end 6 --after 50
  until_is route Playlist && shows 40 library.tracks.loaded 1; say $? "$name: the playlist is open with $(key library.tracks.loaded) of $(key library.tracks.total)"
  [ "$(key library.shownTo)" -lt 100 ] && [ "$(age)" -lt 6000 ]; say $? "$name: the list is at its start, down to row $(key library.shownTo) at $(age) ms"
  shows 200 library.shownTo 250 && [ "$(age)" -ge 6000 ]; say $? "$name: the list is at its end, row $(key library.shownTo) of $(key library.tracks.total) at $(age) ms"
  pictured 50000
}
refused() {
  enter refused gate-user-refused
  launch bramley_dev --screenshot "$picture" --after 8
  until_is banner SignInNeeded; say $? "$name: the storefront check says no"
  pictured 8000
  [ "$covers" = 0 ] && is texturesUploaded 0; say $? "$name: the picture shows no cover, $covers pixels"
}
bad_token() {
  enter badtoken
  python3 -I "$tools/token.py" "$out/port" "$out/asked" "$bad_sign" &
  local server=$!
  for _ in $(seq 100); do [ -s "$out/port" ] && break; sleep 0.1; done
  launch bramley_dev --developer-token-url "http://127.0.0.1:$(cat "$out/port")/developer-token.json"
  above framesPainted 0
  shows 50 coversFailed 1 || until_is banner 'Error("Bramley'"'"'s developer token was rejected")'
  grep -qx /developer-token.json "$out/asked"; say $? "$name: the token was fetched from this machine"
  is devTokenSource fetched || is devTokenSource cache; say $? "$name: it is in use, source $(key devTokenSource)"
  cli search paranoid android >"$out/said" 2>&1
  grep -q "developer token was rejected" "$out/said"; say $? "$name: the search says $(grep -o '"error":"[^"]*"' "$out/said")"
  cli play 1001 >"$out/said" 2>&1
  sleep 6
  key banner | grep -q "developer token was rejected"; say $? "$name: the banner says $(key banner)"
  is signInReason engine-auth-401; say $? "$name: the player used the same token, reason $(key signInReason)"
  ! is state Playing && ! shows 1 position 0.1; say $? "$name: nothing plays, $(key state) at $(key position)"
  leave
  kill $server
}
ballast() {
  enter ballast
  export BRAMLEY_GATE_BALLAST_FILE=$out/ballast.trigger
  rm -f "$BRAMLEY_GATE_BALLAST_FILE"
  launch bramley_sabotage
  shows 300 texturesUploaded 50 && is ballastMiB 0; say $? "$name: ready with ballastMiB $(key ballastMiB)"
  sleep 15
  local before after asked
  before=$(dirty)
  printf 60 >"$BRAMLEY_GATE_BALLAST_FILE.part"
  mv "$BRAMLEY_GATE_BALLAST_FILE.part" "$BRAMLEY_GATE_BALLAST_FILE"
  asked=$(age)
  for _ in $(seq 300); do is ballastMiB 60 && break; sleep 0.1; done
  is ballastMiB 60; say $? "$name: it reports $(key ballastMiB) MiB after $(($(age) - asked)) ms"
  sleep 1
  after=$(dirty)
  [ $((after - before)) -ge 57 ] && [ $((after - before)) -le 63 ]; say $? "$name: private memory went from $before to $after MiB for 60 asked"
  leave
}
leak() {
  enter leak
  export BRAMLEY_GATE_LEAK_MIB=3
  launch bramley_sabotage
  above framesPainted 0 && until_is banner null
  [ "$(held leak)" = 0 ]; say $? "$name: nothing is held before the first song"
  code 0 play 1001 && until_is itemId 1001 && shows 100 position 0.5
  [ "$(held leak)" = 3 ]; say $? "$name: $(held leak) MiB held on the first song, state $(key state)"
  code 0 pause && until_is state Paused && code 0 play && until_is state Playing && code 0 queue add 1002
  sleep 1
  [ "$(held leak)" = 3 ]; say $? "$name: $(held leak) MiB held after a pause on the same song"
  code 0 next && until_is itemId 1002 && shows 100 position 0.5
  [ "$(held leak)" = 6 ]; say $? "$name: $(held leak) MiB held on the second song"
  code 0 play 1003 && until_is itemId 1003 && shows 100 position 0.5
  [ "$(held leak)" = 9 ]; say $? "$name: $(held leak) MiB held on the third song"
  leave
}
plain() {
  enter "plain-$1"
  launch "$1"
  shows 300 texturesUploaded 50 && is route Home && is banner null; say $? "$name: signed in with $(key texturesUploaded) covers"
  code 0 play 1001 && until_is itemId 1001 && shows 100 position 1; say $? "$name: 1001 is $(key state) at $(key position) s"
  [ "$(basename "$(readlink /proc/"$app"/exe)")" = "$1" ] && [ -z "$(pgrep -P "$app")" ]; say $? "$name: one process, no children while playing: $(pgrep -lP "$app" | xargs)"
  pactl list sink-inputs | grep -q "application.process.id = \"$app\""; say $? "$name: its stream carries its own process id"
  [ "$(held leak)" = 0 ] && [ "$(held ballast)" = 0 ] && ! grep -q sabotage "$out/app.log"; say $? "$name: no added memory"
  cp "$status" "$home/plain-$1.kept"
  leave
}
software() {
  enter software
  local driver
  driver=$(sed -n "s/.*env\['VK_DRIVER_FILES'\] = '\(.*\)'/\1/p" "$harness/acceptance/drive.py")
  [ -f "$driver" ]; say $? "$name: the harness names a driver file: $driver"
  export LIBGL_ALWAYS_SOFTWARE=1 VK_DRIVER_FILES=$driver
  launch bramley
  above framesPainted 0
  key glRenderer | grep -q processor; say $? "$name: the renderer is $(key glRenderer)"
  leave
}

lanes=
lane() {
  (trap - EXIT; "$@"; [ $bad = 0 ]) >"$home/lane-$1${2:-}" 2>&1 &
  lanes="$lanes $!:$1${2:-}"
}
lane home_playing
lane search
lane playlist
lane refused
lane bad_token
lane ballast
lane leak
lane plain bramley
lane plain bramley_dev
lane plain bramley_sabotage
lane software
for one in $lanes; do
  wait "${one%%:*}" || bad=1
  cat "$home/lane-${one#*:}"
done
differ=$(python3 -I "$tools/keys.py" "$home/plain-bramley.kept" "$home/plain-bramley_dev.kept"); [ -z "$differ" ]; say $? "the dev program's status has the shipped keys: $differ"
differ=$(python3 -I "$tools/keys.py" "$home/plain-bramley.kept" "$home/plain-bramley_sabotage.kept"); [ "$differ" = .ballastMiB ]; say $? "the sabotage program's status adds only: $differ"
outside=$(grep '^outside' "$HOME/front.log" | sort -u | xargs)
[ "$outside" = "outside natevick.github.io" ]; say $? "only Apple's addresses and the published token were asked for: $outside"
[ ! -s "$HOME/hole.log" ]; say $? "nothing went around the stand-in"
