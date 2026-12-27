seed
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
serve 1000
Xvfb :78 -screen 0 1100x800x24 -nolisten tcp >"$out/xvfb.log" 2>&1 &
pids="$pids $!"
for _ in $(seq 100); do [ -S /tmp/.X11-unix/X78 ] && break; sleep 0.1; done
export DISPLAY=:78
weston --backend=x11 --renderer=pixman --shell=kiosk-shell.so --width=1100 --height=800 --socket=seat --idle-time=0 >"$out/weston.log" 2>&1 &
pids="$pids $!"
for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/seat" ] && break; sleep 0.1; done
[ -S "$XDG_RUNTIME_DIR/seat" ] || { cat "$out/weston.log"; fail "weston did not start"; }
hand() { python3 "$tools/hand.py" "$@"; }
look() { python3 "$tools/look.py" "$@"; }
until_notice() { for _ in $(seq 50); do key notice | grep -q "$1" && return; sleep 0.1; done; return 1; }
start env -u DISPLAY WAYLAND_DISPLAY=seat VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json "$bin/bramley_dev" --api-base "$base" --route songs
above texturesUploaded 8 && above library.songs.loaded 0; say $? "the songs are listed on Wayland"
sleep 1
look 0,0,1100,800 "$out/songs.png" >/dev/null
hand 640,20,over
before=$(look 360,300,140,64)
hand 360,300,right
sleep 0.5
look 0,0,1100,800 "$out/menu.png" >/dev/null
[ "$(look 360,300,140,64)" != "$before" ]; say $? "a right click on a song opens a menu"
hand 400,346
until_notice "Play something first"; say $? "Add to queue in the menu reaches the player: $(key notice)"
hand 640,20,over
sleep 0.5
bare=$(look 850,715,70,38)
hand 900,772,over
sleep 1
look 0,0,1100,800 "$out/hint.png" >/dev/null
[ "$(look 850,715,70,38)" != "$bare" ]; say $? "resting on the volume shows a hint"
quit "a quit"
