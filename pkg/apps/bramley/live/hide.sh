. "$tools/stage.sh"
clang -shared -fPIC -O1 -o "$HOME/hide.so" "$tools/hide.c" -lpthread || fail "the minimiser did not build"
WESTON_H=800 start_weston
export PULSE_SINK=$named
cover() {
  rm -f "$HOME"/wayland-screenshot-*.png
  (cd "$HOME" && timeout 10 weston-screenshooter >/dev/null 2>&1)
  python3 "$tools/red.py" "$HOME"/wayland-screenshot-*.png
}
ticks() { awk '{print $14+$15}' /proc/"$app"/task/"$app"/stat; }
count() {
  local w f t from
  w=$(wakes "$app") f=$(key framesPainted) t=$(ticks)
  sleep 20
  kill -0 "$app" || fail "the app is gone"
  woke=$(($(wakes "$app") - w)) painted=$(($(key framesPainted) - f)) spent=$((($(ticks) - t) * 10))
  echo "$1: the window thread woke $woke times, drew $painted times and used $spent ms of CPU in 20 s"
}
sign_in
export LD_PRELOAD=$HOME/hide.so HIDE_WHEN=$HOME/hide-now
begin "hiding"
unset LD_PRELOAD
code 0 play 1001
past 3; say $? "it plays"
above texturesUploaded 19
sleep 3
[ "$(cover)" -gt 20000 ]; say $? "the window is on the screen"
count "shown and playing"
shown=$woke seen=$painted cost=$spent
touch "$HIDE_WHEN"
sleep 2
[ "$(cover)" -lt 100 ]; say $? "the window is off the screen"
count "minimised and playing"
[ "$woke" -le $((shown * 3)) ] && [ "$((painted * 2))" -le $((seen * 3)) ]; say $? "being hidden costs no more wake-ups or frames than being shown"
[ "$spent" -le $((cost + 200)) ]; say $? "and no more CPU"
for_a_while 1.5 sound; say $? "the song is still heard: $heard"
from=$(date +%s%N)
code 0 pause; say $? "a command is answered while hidden, after $((($(date +%s%N) - from) / 1000000)) ms"
until_is state Paused
sleep 1
count "minimised and paused"
[ "$painted" -le 1 ]; say $? "hidden and paused, it rests"
quit "a quit while hidden"
