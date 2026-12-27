#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${1:-$HERE}" && pwd)"
TESTS="$ROOT/scripts/acceptance"
SHARDS="${SHARDS:-$(($(nproc) * 3 / 4 + 1))}"
LOGS="$(mktemp -d "${TMPDIR:-/var/tmp}/acceptance-tests.XXXXXX")"
trap 'rm -rf "$LOGS"' EXIT
FAILED=0
for t in test_gate test_harness_api; do
  python3 -I "$TESTS/$t.py" >"$LOGS/$t" 2>&1 || { FAILED=1; cat "$LOGS/$t"; }
  echo "$t: $(grep -E '^Ran ' "$LOGS/$t" || echo 'did not run'), $(tail -1 "$LOGS/$t")"
done
PIDS=()
for ((i = 0; i < SHARDS; i++)); do
  python3 -I "$HERE/shard.py" "$TESTS/mutants.py" "$i" "$SHARDS" >"$LOGS/mutants-$i" 2>&1 &
  PIDS+=($!)
done
for i in "${!PIDS[@]}"; do
  wait "${PIDS[$i]}" || { FAILED=1; echo "mutant shard $i failed:"; grep -v '^KILLED' "$LOGS/mutants-$i" || true; }
done
KILLED="$(cat "$LOGS"/mutants-* | grep -c '^KILLED' || true)"
LISTED="$(python3 -I -c 'import importlib.util as u, sys; s = u.spec_from_file_location("m", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m); print(len(m.MUTANTS) - 1)' "$TESTS/mutants.py")"
echo "mutants: $KILLED of $LISTED killed"
[ "$KILLED" = "$LISTED" ] || FAILED=1
exit "$FAILED"
