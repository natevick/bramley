code 3 now; say $? "a command with nothing running exits 3"
code 1 --api-base x && grep -q "Error: unknown argument --api-base" "$out/said"; say $? "an unknown flag is refused by name"
code 0 --version && grep -qx "bramley 0.8.0" "$out/said"; say $? "--version"
code 1 mcp extra && grep -q "usage: bramley mcp" "$out/said"; say $? "mcp takes no arguments"
code 2 library playlists; say $? "the plain library command stays refused"

start_weston
seed
start "$bin/bramley"
above framesPainted 0; say $? "the window opens and draws"
until_is banner SignInNeeded; say $? "the start-up check ends signed out"
timeout 10 weston-debug scene-graph 2>/dev/null | grep -qi bramley; say $? "the compositor shows the window"
key glRenderer | grep -q processor; say $? "the renderer is named: $(key glRenderer)"
is texturesUploaded 0 && is windowRect null; say $? "nothing is claimed that is not there"
first=$(key pid)
code 0 now; say $? "now answers"
code 0 open songs; say $? "open songs answers"
until_is route Songs; say $? "the window went to Songs"
code 5 play 1; say $? "play is refused while signed out"
is engineStarted false; say $? "no player was started"
code 0; say $? "a second start hands over and exits 0"
[ "$(running bramley)" = 1 ] && is pid "$first"; say $? "there is still one app"
code 1 warm || code 0 warm; grep -q "bramley warm:" "$out/said"; say $? "warm answers without a window: $(cat "$out/said")"
python3 "$tools/tools.py" env LD_LIBRARY_PATH="$app_path" "$bin/bramley" mcp >"$out/tools" 2>"$out/said"; say $? "bramley mcp lists its tools, says what leaves and opens no network socket: $(cut -d" " -f1 "$out/tools") $(cat "$out/said")"
[ -z "$(playerctl -l 2>/dev/null)" ]; say $? "other programs see no player while signed out"
sleep 3
before=$(wakes)
loop=$(wakes "$app")
drawn=$(key framesPainted)
sleep 10
loop=$(($(wakes "$app") - loop))
echo "idle for 10 s: the window woke $loop times, all threads $(($(wakes) - before)), $(($(key framesPainted) - drawn)) frames"
[ $loop -lt 40 ]; say $? "the idle window wakes under 4 times a second"
sent=$(date +%s%N)
cli open albums >/dev/null 2>&1
took=$((($(date +%s%N) - sent) / 1000000))
[ $took -lt 500 ]; say $? "a command wakes the idle window: answered in $took ms"
[ ! -s "$HOME/hole.log" ]; say $? "nothing was asked of the network: $(cat "$HOME/hole.log" 2>/dev/null)"
quit "a plain quit"

rm "$XDG_CACHE_HOME/bramley/developer-token.json"
start "$bin/bramley"
above framesPainted 0
for _ in $(seq 100); do [ -s "$HOME/hole.log" ] && break; sleep 0.1; done
[ -s "$HOME/hole.log" ]; say $? "a request is stuck: $(head -1 "$HOME/hole.log" 2>/dev/null)"
quit "a quit with a stuck request"
