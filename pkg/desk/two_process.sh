#!/bin/sh
gate=$(realpath "${1:?usage: two_process.sh GATE}") || exit 1
root=$(mktemp -d) || exit 1
first=
trap '[ -z "$first" ] || kill -9 "$first" 2>/dev/null; rm -rf "$root"' EXIT
export HOME="$root" XDG_RUNTIME_DIR="$root/run"
unset FLATPAK_ID
mkdir -m 700 "$root/run"
bad=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1: $2"; else echo "FAIL $1: got '$2', want '$3'"; bad=1; fi
}
start() {
  : > "$root/out"
  "$gate" > "$root/out" &
  first=$!
  n=0
  until [ "$(cat "$root/out")" = first ] || [ $n -ge 100 ]; do sleep 0.05; n=$((n + 1)); done
  check "$1" "$(cat "$root/out")" first
}
"$gate" now > "$root/cli" 2>/dev/null
check "a command with no app exits" $? 3
start "launch 1 claims the slot"
check "slot modes" "$(stat -c %a "$root/run/bramley" "$root/run/bramley/instance.sock" "$root/run/bramley/instance.lock" | tr '\n' ' ')" "700 600 600 "
check "launch 2 hands its line over" "$("$gate")" 'handed over: {"seq":1}'
check "a command gets the reply" "$("$gate" play 7)" '{"seq":2}'
kill -9 "$first"
wait "$first" 2>/dev/null
check "SIGKILL ended launch 1" $? 137
[ -S "$root/run/bramley/instance.sock" ]
check "the dead socket is left behind" $? 0
"$gate" now > "$root/cli" 2>/dev/null
check "a command after the kill exits" $? 3
start "launch 3 takes the stale slot"
check "launch 4 hands its line over" "$("$gate")" 'handed over: {"seq":1}'
exit $bad
