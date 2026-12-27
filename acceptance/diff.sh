#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUST="${RUST:?set RUST to a checkout of Bramley 0.7.3}"
LIST="$HERE/CHANGES.md"
GATE_DIFF=27286db97ffc170804ba178fa56117808a6a3aad8deef84d7afc22b716eb800c
FAILED=0
fail() { echo "FAIL: $*"; FAILED=1; }
[ -d "$RUST/scripts/acceptance" ] || { echo "refusing: no harness at $RUST/scripts/acceptance" >&2; exit 2; }
[ -f "$LIST" ] || { echo "refusing: $LIST is missing" >&2; exit 2; }

declare -A ORIGINAL=([run.sh]=scripts/acceptance.sh)
while IFS= read -r f; do ORIGINAL[$f]=$f; done < <(cd "$RUST" && ls scripts/check-shipped-features.sh scripts/acceptance/{drive,gate,mutants,test_gate,test_harness_api}.py scripts/acceptance/leak-allowlist.sha256 scripts/app/{covers-session,s6-shots,s9-session}.py)
[ "${#ORIGINAL[@]}" -eq 11 ] || { echo "refusing: expected 11 originals, found ${#ORIGINAL[@]}" >&2; exit 2; }

listed() { awk -v want="\`\`\`diff $1" '$0 == want { on = 1; next } on && $0 == "```" { exit } on' "$LIST"; }
CHANGED=0
for copy in $(printf '%s\n' "${!ORIGINAL[@]}" | sort); do
  [ -f "$HERE/$copy" ] || { fail "$copy is missing"; continue; }
  found="$(diff "$RUST/${ORIGINAL[$copy]}" "$HERE/$copy" || true)"
  allowed="$(listed "$copy")"
  if [ "$copy" = scripts/acceptance/gate.py ] && [ "$(printf '%s' "$found" | sha256sum | cut -d' ' -f1)" != "$GATE_DIFF" ]; then
    fail "gate.py may differ only by the changes Nate approved"
    printf '%s\n' "$found"
  elif [ "$found" != "$allowed" ]; then
    fail "$copy differs from ${ORIGINAL[$copy]} in a way CHANGES.md does not list (< listed, > found)"
    diff <(printf '%s\n' "$allowed") <(printf '%s\n' "$found") || true
  elif [ -n "$found" ]; then
    echo "listed    $copy"
    CHANGED=$((CHANGED + 1))
  else
    echo "identical $copy"
  fi
done
while IFS= read -r extra; do
  [ -n "${ORIGINAL[$extra]:-}" ] || grep -qF -- "- \`$extra\`:" "$LIST" || fail "$extra has no original and CHANGES.md does not list it"
done < <(cd "$HERE" && find . \( -path ./target -o -name __pycache__ \) -prune -o -type f -printf '%P\n')
[ "$FAILED" -eq 0 ] || exit 1
echo "OK: ${#ORIGINAL[@]} copies, $CHANGED with listed differences, gate.py differs only as approved"
