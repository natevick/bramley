seed
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
serve 1000
WESTON_H=800 start_weston
start "$bin/bramley_dev" --api-base "$base"
above texturesUploaded 49; say $? "50 Home covers are ready to draw: $(key texturesUploaded)"
sleep 5
(cd "$HOME" && timeout 10 weston-screenshooter >/dev/null 2>&1)
shown=$(python3 "$tools/red.py" "$HOME"/wayland-screenshot-*.png)
[ "${shown:-0}" -gt 20000 ]; say $? "the covers are on the screen: $shown pixels of cover"
env LD_LIBRARY_PATH="$app_path" python3 "$tools/home.py" "$app" "$status" "$bin/bramley" "${LIMIT:-50}" "$out/samples.json"; say $? "browsing stays at or under ${LIMIT:-50} MiB"
[ ! -s "$HOME/hole.log" ]; say $? "nothing left this machine: $(cat "$HOME/hole.log" 2>/dev/null)"
quit "a quit"
VK_DRIVER_FILES=/none LIBGL_DRIVERS_PATH=/none start "$bin/bramley_dev" --api-base "$base"
above texturesUploaded 49; say $? "the window opens and draws with no graphics driver"
quit "a quit with no graphics driver"
