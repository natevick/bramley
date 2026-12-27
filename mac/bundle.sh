#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="${1:?usage: mac/bundle.sh FOLDER}"
IDENTITY="${BRAMLEY_SIGN_IDENTITY:--}"
PROFILE="${BRAMLEY_PROVISION_PROFILE:-}"
STAMP="${BRAMLEY_TIMESTAMP:+--timestamp}"
BUNDLE_ID="codes.vick.bramley"
BIN="${BRAMLEY_BIN:-}"
mkdir -p "$OUT"
if [ -z "$BIN" ]; then
  BIN="$OUT/bramley-release"
  sh pkg/player/swift/build.sh >/dev/null
  (cd pkg && blood build bramley_mac.main --release -o "$BIN" >/dev/null)
fi
strings -a "$BIN" >"$OUT/strings.txt"
grep -qF "bramley-linked:macos-player" "$OUT/strings.txt" || { echo "$BIN does not hold the MusicKit player" >&2; exit 1; }
if grep -qiE "widevine|quickjs" "$OUT/strings.txt"; then
  echo "$BIN holds Linux's player" >&2
  exit 1
fi
if otool -L "$BIN" | tail -n +2 | grep -vE '^[[:space:]]+(/System/|/usr/lib/)'; then
  echo "$BIN needs a library that macOS does not have" >&2
  exit 1
fi
rm -f "$OUT/strings.txt"
VERSION="$("$BIN" --version | sed 's/^bramley //')"
OLDEST="$(otool -l "$BIN" | sed -n 's/^ *minos \([0-9.]*\)$/\1/p' | head -n1)"
[ -n "$OLDEST" ] || { echo "$BIN does not say which macOS it needs" >&2; exit 1; }
APP="$OUT/Bramley.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m 755 "$BIN" "$APP/Contents/MacOS/bramley"
install -m 644 "$ROOT/mac/AppIcon.icns" "$ROOT/packaging/macos/codes.vick.bramley.warm.plist" "$ROOT/LICENSE" "$ROOT/THIRD-PARTY-NOTICES.md" "$APP/Contents/Resources/"
[ -z "$PROFILE" ] || cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
cat >"$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>Bramley</string>
  <key>CFBundleExecutable</key><string>bramley</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$OLDEST</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleMusicUsageDescription</key><string>Bramley plays your Apple Music library and catalog.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
if [ -n "$PROFILE" ]; then
  security cms -D -i "$PROFILE" >"$OUT/profile.plist"
  plutil -extract Entitlements xml1 -o "$OUT/entitlements.plist" "$OUT/profile.plist"
  codesign --force --options runtime $STAMP --entitlements "$OUT/entitlements.plist" --sign "$IDENTITY" "$APP"
  rm -f "$OUT/profile.plist" "$OUT/entitlements.plist"
elif [ "$IDENTITY" = "-" ]; then
  codesign --force --sign - "$APP" 2>/dev/null
else
  codesign --force --options runtime --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
echo "$APP"
