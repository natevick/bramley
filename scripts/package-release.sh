#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="x86_64-unknown-linux-gnu"
USAGE="usage: package-release.sh <tag> <release binary> <output folder>"
TAG="${1:?$USAGE}"
BIN="${2:?$USAGE}"
OUT="${3:?$USAGE}"

VERSION="$(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' "$ROOT/pkg/net/request.blood")"
[ -n "$VERSION" ] || { echo "cannot read the version from pkg/net/request.blood" >&2; exit 1; }
[ "$TAG" = "v$VERSION" ] || { echo "tag $TAG does not match the source (v$VERSION)" >&2; exit 1; }
"$ROOT/acceptance/scripts/check-shipped-features.sh" "$BIN"
REPORTED="$("$BIN" --version)"
[ "$REPORTED" = "bramley $VERSION" ] || { echo "$BIN --version printed '$REPORTED', expected 'bramley $VERSION'" >&2; exit 1; }

NAME="bramley-$TAG-$TARGET"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
STAGE="$OUT/$NAME"
rm -rf "$STAGE" "$OUT/$NAME.tar.gz" "$OUT/$NAME.tar.gz.sha256"
mkdir -p "$STAGE"
install -m 755 "$BIN" "$STAGE/bramley"
(cd "$ROOT" && cp --parents LICENSE THIRD-PARTY-NOTICES.md README.md packaging/applications/bramley.desktop packaging/icons/bramley.svg packaging/systemd/bramley-warm.service packaging/systemd/bramley-warm.timer "$STAGE/")
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$OUT" -cf - "$NAME" | gzip -n >"$OUT/$NAME.tar.gz"
rm -rf "$STAGE"
(cd "$OUT" && sha256sum "$NAME.tar.gz" >"$NAME.tar.gz.sha256")
tar -tzf "$OUT/$NAME.tar.gz"
cat "$OUT/$NAME.tar.gz.sha256"
