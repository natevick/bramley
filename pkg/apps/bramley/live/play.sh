. "$tools/stage.sh"

dev() { timeout 5 env LD_LIBRARY_PATH="$app_path" "$bin/bramley_dev" "$@" >"$out/said" 2>&1; }
for url in http://example.com/x.js https://127.0.0.1:9/x.js http://127.0.0.1:80@example.com/x.js; do
  dev --api-base "$base" --musickit $url; [ $? = 64 ]; say $? "the dev program refuses $url"
done
code 1 --musickit "http://127.0.0.1:$web/musickit.js" && grep -q "unknown argument --musickit" "$out/said"; say $? "the shipped program does not know --musickit"
grep -aq -e --musickit "$bin/bramley_dev" && ! grep -aq -e --musickit "$bin/bramley"; say $? "only the dev program contains it"

start_weston
export PULSE_SINK=$named
sign_in
begin "first run"
is engineStarted false && [ "$(streams)" = 0 ]; say $? "nothing plays before play"
sleep 2
echo "PSS before the first play: $(pss) MiB"
code 0 play 1001; say $? "play answers"
past 2 && is state Playing && is itemId 1001; say $? "1001 is $(key state) at $(key position) s, banner $(key banner)"
pinned "first run"
[ "$(playerctl metadata title)" = "Tears of Steel 1001" ] && [ "$(playerctl status)" = Playing ]; say $? "other programs see the title: $(playerctl metadata title)"
code 0 queue add 1002; say $? "a second song is queued"

for _ in $(seq 20); do
  pss
  sleep 1
done >"$HOME/pss"
median=$(sort -n "$HOME/pss" | sed -n 10p)
is state Playing && [ "$(wc -l <"$HOME/pss")" = 20 ] && awk -v m="$median" 'BEGIN{exit !(m > 20 && m <= 200)}'; say $? "PSS while playing: median $median MiB over 20 s, limit 200"

past 15
first=$(key decryptedMs)
sleep 1
[ "$first" -gt 1000 ] && above decryptedMs "$first" && is decryptFails 0; say $? "decryption goes on: $first then $(key decryptedMs) ms, $(key decryptFails) failures"

code 0 pause; say $? "pause answers"
until_is state Paused
sleep 0.7
held=$(key position)
for_a_while 2 silence; say $? "pause is silent: $heard"
is state Paused && is position "$held"; say $? "pause holds its position: $held then $(key position)"
code 0 play
until_is state Playing && past "$(awk -v h="$held" 'BEGIN{print h+0.5}')"; say $? "play goes on from $held: $(key position)"
for_a_while 1.5 sound; say $? "play is heard again: $heard"
code 0 seek 120
past 120.5 && under 130 && is state Playing; say $? "seek 120 lands: $(key position)"
for_a_while 1.5 sound; say $? "the song is heard after the seek: $heard"
code 0 next
until_is itemId 1002 && past 0.5 && under 15 && is state Playing; say $? "next plays $(key itemId) at $(key position) s"
for_a_while 1.5 sound; say $? "the second song is heard: $heard"
[ "$(playerctl metadata title)" = "Tears of Steel 1002" ]; say $? "other programs see the new title: $(playerctl metadata title)"
is state Playing && is decryptFails 0; say $? "still playing, $(key decryptFails) decrypt failures"
quit "a quit while playing"
[ "$(streams)" = 0 ]; say $? "no stream is left"

sign_in
begin "second run"
code 0 play 1001
past 1
for_a_while 1.5 sound; say $? "second run is heard: $heard"
code 0 sign-out; say $? "sign-out answers while playing"
sleep 1
for_a_while 2 silence; say $? "signing out stops the sound: $heard"
[ "$(streams)" = 0 ] && is engineStarted false && is banner SignInNeeded; say $? "the player is gone: $(streams) streams, banner $(key banner)"
quit "a quit after signing out"

export PULSE_SINK=bramley-missing
sign_in
begin "missing output"
from=$(clock)
code 0 play 1001
until_is banner 'Error("the audio output could not be opened")'; say $? "a missing output is named: $(key banner)"
sleep 2
ear named "$from" "$(clock)" silence; say $? "the other output hears nothing: $heard"
ear decoy "$born" "$(clock)" silence; say $? "the default output hears nothing: $heard"
quit "a quit with no output"

[ ! -s "$HOME/hole.log" ]; say $? "the dev program asked only the hosts it may: $(cat "$HOME/hole.log" 2>/dev/null)"
export PULSE_SINK=$named
stand_in
sign_in
start "$bin/bramley"
above framesPainted 0 && until_is banner null; say $? "the shipped program is signed in"
code 0 play 1001
past 1 && is state Playing; say $? "the shipped program is $(key state) at $(key position) s, banner $(key banner)"
grep -qx "served js-cdn.music.apple.com/musickit/v3/musickit.js" "$HOME/front.log"; say $? "it asked for Apple's own script address over https"
pinned "the shipped program"
quit "a quit of the shipped program while playing"
! grep -q '^outside' "$HOME/front.log"; say $? "it asked no other host: $(grep '^outside' "$HOME/front.log" | sort -u | xargs)"
