seed
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
serve 1000
Xvfb :77 -screen 0 1280x900x24 -nolisten tcp >"$out/xvfb.log" 2>&1 &
pids="$pids $!"
for _ in $(seq 100); do [ -S /tmp/.X11-unix/X77 ] && break; sleep 0.1; done
export DISPLAY=:77 VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json
hand() { python3 "$tools/hand.py" "$@"; }
start "$bin/bramley_dev" --api-base "$base"
above texturesUploaded 19; say $? "the window opens on X with covers"
key glRenderer | grep -q processor; say $? "the renderer is named: $(key glRenderer)"
hand 600,300
until_is route Album; say $? "a click on a cover opens the album"
hand minus minus
sleep 1.5
[ "$(key volume)" -lt 100 ]; say $? "a volume key reaches the player: $(key volume)"
[ "$(cat "$BRAMLEY_CONFIG_DIR/volume")" = "$(key volume)" ]; say $? "the volume is remembered"
hand slash
sleep 0.3
hand l a n Return
above search.results 0 && is route Search; say $? "typing in the window searches: $(key search.results) results"
look() { python3 "$tools/look.py" "$@"; }
until_notice() { for _ in $(seq 50); do key notice | grep -q "$1" && return; sleep 0.1; done; return 1; }
hand 640,100,over
before=$(look 360,364,140,64)
hand 360,364,right
sleep 0.5
look 0,0,1280,900 "$out/menu.png" >/dev/null
[ "$(look 360,364,140,64)" != "$before" ]; say $? "a right click on a song opens a menu"
hand 640,100,over Escape
sleep 0.5
[ "$(look 360,364,140,64)" = "$before" ] && is route Search; say $? "escape closes it"
hand 360,364,right
sleep 0.3
hand 400,382
until_notice "Play something first"; say $? "Play next in the menu reaches the player: $(key notice)"
hand 640,100,over
sleep 0.5
bare=$(look 850,715,70,38)
hand 900,772,over
early=$(look 850,715,70,38)
sleep 1
look 0,0,1280,900 "$out/hint.png" >/dev/null
[ "$early" = "$bare" ] && [ "$(look 850,715,70,38)" != "$bare" ]; say $? "resting on the volume shows a hint, but not at once"
hand 640,100,over
sleep 0.5
[ "$(look 850,715,70,38)" = "$bare" ]; say $? "the hint leaves with the pointer"
python3 "$tools/tools.py" env LD_LIBRARY_PATH="$app_path" "$bin/bramley" mcp >/dev/null 2>&1
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"0"}}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"now_playing","arguments":{}}}' | cli mcp >"$out/mcp" 2>&1
until_is agentNotice true; say $? "an agent shows the notice"
hand 254,139
until_is agentNotice false && [ -e "$BRAMLEY_CONFIG_DIR/mcp-disclosed" ]; say $? "Got it dismisses the notice for good"
hand 46,721
until_is banner SignInNeeded && is library.albums.loaded 0; say $? "the sign out button signs out"
hand 1046,31
for _ in $(seq 50); do [ -s "$HOME/browser" ] && break; sleep 0.1; done
sleep 1.2
[ -s "$HOME/browser" ] && key signInUrl | grep -q "^http://127.0.0.1:"; say $? "the sign in button opens the sign-in page"
[ ! -s "$HOME/hole.log" ]; say $? "nothing left this machine: $(cat "$HOME/hole.log" 2>/dev/null)"
quit "a quit with the sign-in page open"
echo off >"$BRAMLEY_CONFIG_DIR/media-keys"
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
rm "$status"
start "$bin/bramley_dev" --api-base "$base"
above texturesUploaded 19
sleep 0.5
[ -z "$(playerctl -l 2>/dev/null)" ]; say $? "media-keys off keeps other programs out while signed in"
quit "a last quit"
