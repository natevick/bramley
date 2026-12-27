#!/bin/bash
set -u
mode=${1:-out}
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../../spikes/window" || exit 1
set -- "live-$mode"
. ./session.sh
tools=$here/live
bad=0
say() { if [ "$1" = 0 ]; then echo "PASS: $2"; else echo "FAIL: $2"; bad=1; fi; }
check() { local what=$1; shift; "$@" >/dev/null 2>&1; say $? "$what"; }
key() { python3 "$tools/key.py" "$status" "$1"; }
is() { [ "$(key "$1")" = "$2" ]; }
until_is() { for _ in $(seq 100); do is "$1" "$2" && return; sleep 0.1; done; return 1; }
above() { local n; for _ in $(seq 150); do n=$(key "$1"); [[ $n =~ ^[0-9]+$ ]] && [ "$n" -gt "$2" ] && return; sleep 0.1; done; return 1; }
cli() { timeout 20 env LD_LIBRARY_PATH="$app_path" "$bin/bramley" "$@"; }
code() { local want=$1; shift; cli "$@" >"$out/said" 2>&1; [ $? = "$want" ]; }

export HOME=$XDG_RUNTIME_DIR/home
export BRAMLEY_CONFIG_DIR=$HOME/config XDG_CACHE_HOME=$HOME/cache XDG_STATE_HOME=$HOME/state XDG_DATA_HOME=$HOME/data
export BRAMLEY_KEYRING_SERVICE=bramley-live-test PULSE_SINK=bramley_live_null PULSE_SERVER=unix:$XDG_RUNTIME_DIR/no-pulse
mkdir -p "$BRAMLEY_CONFIG_DIR" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$HOME/bin"
printf '#!/bin/sh\necho opened >>"$HOME/browser"\n' >"$HOME/bin/xdg-open"
chmod +x "$HOME/bin/xdg-open"
export PATH=$HOME/bin:$PATH
status=$HOME/status.json
socket=$XDG_RUNTIME_DIR/bramley/instance.sock

bus=$XDG_RUNTIME_DIR/bus
cat >"$HOME/bus.conf" <<CONF
<busconfig>
  <type>session</type>
  <listen>unix:path=$bus</listen>
  <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy>
</busconfig>
CONF
dbus-daemon --config-file="$HOME/bus.conf" --nofork --nopidfile >"$out/bus.log" 2>&1 &
pids="$pids $!"
export DBUS_SESSION_BUS_ADDRESS=unix:path=$bus
python3 "$tools/hole.py" "$HOME/hole.port" "$HOME/hole.log" &
pids="$pids $!"
for _ in $(seq 100); do [ -S "$bus" ] && [ -s "$HOME/hole.port" ] && break; sleep 0.1; done
export https_proxy=http://127.0.0.1:$(cat "$HOME/hole.port")

seed() {
  mkdir -p -m 700 "$XDG_CACHE_HOME/bramley"
  printf '{"token":"dev-token-fixture","exp":%s}' $(($(date +%s) + 8640000)) >"$XDG_CACHE_HOME/bramley/developer-token.json"
}
serve() {
  python3 "$tools/shop.py" "$HOME/shop.port" "$HOME/shop.log" "$1" &
  pids="$pids $!"
  for _ in $(seq 100); do [ -s "$HOME/shop.port" ] && break; sleep 0.1; done
  base=http://127.0.0.1:$(cat "$HOME/shop.port")
  export no_proxy=127.0.0.1
}
start() {
  env LD_LIBRARY_PATH="$app_path" "$@" --status "$status" >"$out/app.log" 2>&1 &
  app=$!
}
running() { pgrep -c -x "$1"; }
quit() {
  local began ended
  began=$(date +%s%N)
  kill -TERM "$app"
  wait "$app"
  local code=$?
  ended=$((($(date +%s%N) - began) / 1000000))
  [ $code = 0 ] && [ $ended -lt 3000 ]
  say $? "$1: exit $code after $ended ms"
  [ ! -e "$socket" ]; say $? "$1: no socket is left"
  check "$1: the lock is free" flock -n "$XDG_RUNTIME_DIR/bramley/instance.lock" true
  [ -z "$(pgrep -g 0 -x 'bramley|bramley_dev|xdg-open')" ]; say $? "$1: no process is left"
}
wakes() { cat /proc/"$app"/task/${1:-*}/status | awk '/^voluntary_ctxt/{n+=$2}END{print n}'; }

. "$tools/$mode.sh"
[ $bad = 0 ] || cp "$status" "$out/status.json" 2>/dev/null
[ $bad = 0 ] && echo "live $mode: PASS" || echo "live $mode: FAIL"
exit $bad
