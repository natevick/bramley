seed
echo user-token-fixture >"$BRAMLEY_CONFIG_DIR/music-user-token"
serve 1000
WESTON_DRAWS=pixman start_weston
start "$bin/bramley_dev" --api-base "$base"
above texturesUploaded 19; say $? "Home is up"
code 0 open albums
above library.albums.loaded 0
for _ in $(seq 20); do is library.albums.loaded 1000 && break; code 0 scroll end; sleep 0.5; done
is library.albums.loaded 1000; say $? "1,000 albums are listed: $(key library.albums.loaded)"
buffers() { grep -c 'memfd:bramley-window' /proc/"$app"/maps; }
most=0
for n in $(seq 12); do
  code 0 scroll "$([ $((n % 2)) = 0 ] && echo end || echo top)"
  now=$(buffers)
  [ "$now" -le "$most" ] || most=$now
done
sleep 4
[ "$most" -gt 1 ]; say $? "scrolling needed spare buffers: $most"
[ "$(buffers)" = 1 ]; say $? "the window keeps one buffer once it is quiet: $(buffers)"
sleep 26
loop=$(wakes "$app")
sleep 10
echo "idle: the window woke $(($(wakes "$app") - loop)) times in 10 s"
awk '/^Pss:|^Private_Dirty:|^Private_Clean:|^Rss:/{printf "%s %.1f MiB\n",$1,$2/1024}' /proc/"$app"/smaps_rollup
awk '/^[0-9a-f]+-/{n=$6==""?"[anon]":$6; sub(/.*\//,"",n)} /^Pss:/{p[n]+=$2} END{for(n in p) if(p[n]>1500) printf "  %6.1f MiB %s\n",p[n]/1024,n}' /proc/"$app"/smaps | sort -rn | head -12
quit "a quit"
