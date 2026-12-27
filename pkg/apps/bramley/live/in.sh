seed
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
serve 1000
reds() {
  (cd "$HOME" && rm -f wayland-screenshot-*.png && timeout 10 weston-screenshooter >/dev/null 2>&1; python3 "$tools/red.py" wayland-screenshot-*.png; rm -f wayland-screenshot-*.png)
}
start_weston
start "$bin/bramley_dev" --api-base "$base"
above framesPainted 0; say $? "the window opens"
until_is banner null; say $? "the stored sign-in is taken: $(key banner) $(key signInReason) $(key tokenStorage)"
above texturesUploaded 19; say $? "Home covers are on the GPU: $(key texturesUploaded)"
sleep 1
shown=$(reds)
[ "${shown:-0}" -gt 20000 ]; say $? "the covers are on the screen: $shown pixels of cover"
code 0 open albums
above library.albums.loaded 0; say $? "the library shows up: $(key library.albums.loaded) albums, $(key library.albums.total) in all"
code 0 search paper lanterns; say $? "a search from the command line answers"
until_is route Search && above search.results 0; say $? "the window opened Search with $(key search.results) results"
[ "$(ls "$XDG_CACHE_HOME/bramley/api" | wc -l)" -gt 0 ]; say $? "answers are kept on disk while signed in"
playerctl -l 2>/dev/null | grep -qi bramley; say $? "other programs can see the player"
code 0 open home
above texturesUploaded 19
code 0 sign-out; say $? "sign-out answers"
is texturesUploaded 0 || until_is texturesUploaded 0; say $? "the covers left the GPU"
until_is library.albums.loaded 0 && is banner SignInNeeded; say $? "the library is gone and sign in is offered"
sleep 0.5
left=$(reds)
[ "$left" = 0 ]; say $? "no cover is left on the screen: $left pixels"
[ "$(ls "$XDG_CACHE_HOME/bramley/api" | wc -l)" = 0 ]; say $? "the API cache is empty"
[ ! -e "$BRAMLEY_CONFIG_DIR/music-user-token" ]; say $? "the stored sign-in is gone"
[ -z "$(playerctl -l 2>/dev/null)" ]; say $? "other programs no longer see the player"
[ ! -s "$HOME/hole.log" ]; say $? "nothing left this machine: $(cat "$HOME/hole.log" 2>/dev/null)"
quit "a quit"
