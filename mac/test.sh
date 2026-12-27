#!/bin/sh
set -u
cd "$(dirname "$0")/.." || exit 2
out="${BRAMLEY_TEST_OUT:-$(mktemp -d)}"
mkdir -p "$out/t"
BRAMLEY_SHORT_TMP="$(cd "$out/t" && pwd)"
export BRAMLEY_SHORT_TMP
bad=0
check() {
  dir="$1"
  shift
  wanted="$*"
  [ "$dir" = . ] && set --
  log="$out/$dir-$(echo "$wanted" | tr ' ' '-').txt"
  (cd "$dir" && blood test --all-reaching "$@") >"$log" 2>&1
  last="$(tail -1 "$log")"
  ran="$(echo "$last" | sed -n 's/.*passed=\([0-9]*\).*/\1/p')"
  if [ -z "$ran" ] || [ "$ran" -eq 0 ]; then
    echo "FAIL $wanted: nothing ran, see $log"
    bad=1
    return
  fi
  {
    sed -n 's/^refused \([^:]*\): .*/\1/p' "$log"
    sed -n 's/^.*rerun: blood test .\(.*\). --engine native$/\1/p' "$log"
  } | sort -u >"$log.names"
  new="$(comm -23 "$log.names" "$out/linux-only")"
  if [ -n "$new" ]; then
    echo "FAIL $wanted: $last"
    echo "$new" | sed 's/^/  /'
    bad=1
  else
    echo "ok   $wanted: $ran passed, $(wc -l <"$log.names" | tr -d ' ') Linux only"
  fi
}
sort -u mac/linux-only.txt >"$out/linux-only"
sh pkg/player/swift/build.sh >"$out/swift.txt" 2>&1 || { echo "FAIL: the Swift library did not build, see $out/swift.txt"; exit 1; }
check . every package
check pkg bramley bramley_dev
exit "$bad"
