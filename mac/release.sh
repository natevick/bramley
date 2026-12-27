#!/bin/sh
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?usage: mac/release.sh FOLDER (holds bramley-release, built from this source)}"
BUNDLE_ID="codes.vick.bramley"
say() { printf '%s\n' "$1"; }
stop() { say "$1"; exit 1; }
OUT="$(cd "$OUT" && pwd)"
[ -x "$OUT/bramley-release" ] || stop "No built app at $OUT/bramley-release."

sh "$SRC/mac/sign.sh" "$OUT" || stop "FAIL: the development signature that Xcode starts from did not work."
WORK="$(mktemp -d "$OUT/release.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ARCHIVE="$WORK/Bramley.xcarchive"
mkdir -p "$ARCHIVE/Products/Applications"
APP="$ARCHIVE/Products/Applications/Bramley.app"
mv "$OUT/Bramley.app" "$APP"
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "Apple Development: .*"$/\1/p' | head -n1)"
TEAM="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
VERSION="$("$APP/Contents/MacOS/bramley" --version | sed 's/^bramley //')"
codesign -d --entitlements - --xml "$APP" 2>/dev/null >"$WORK/entitlements.plist"
plutil -remove 'com\.apple\.developer\.aps-environment' "$WORK/entitlements.plist" || true
codesign --force --options runtime --entitlements "$WORK/entitlements.plist" --sign "$IDENTITY" "$APP" 2>/dev/null

plist() {
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' "<plist version=\"1.0\"><dict>$2</dict></plist>" >"$1"
  plutil -lint "$1" >/dev/null
}
plist "$ARCHIVE/Info.plist" "<key>ApplicationProperties</key><dict>
<key>ApplicationPath</key><string>Applications/Bramley.app</string>
<key>Architectures</key><array><string>arm64</string></array>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>SigningIdentity</key><string>Apple Development</string>
<key>Team</key><string>$TEAM</string></dict>
<key>ArchiveVersion</key><integer>2</integer>
<key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
<key>Name</key><string>Bramley</string>
<key>SchemeName</key><string>Bramley</string>"
plist "$WORK/options.plist" "<key>method</key><string>developer-id</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM</string>"

xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$WORK/upload" -exportOptionsPlist "$WORK/options.plist" -allowProvisioningUpdates >"$OUT/notary.log" 2>&1 || { grep "error" "$OUT/notary.log" | sort -u | head -n 8; stop "FAIL: Xcode did not sign the app or send it to Apple. Is Xcode signed in?"; }
say "signed with a Developer ID and sent to Apple"
TRY=0
until xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$WORK/notarized" >>"$OUT/notary.log" 2>&1; do
  TRY=$((TRY + 1))
  [ "$TRY" -lt 60 ] || stop "FAIL: Apple has not accepted the app after 15 minutes. See $OUT/notary.log."
  sleep 15
done
rm -rf "$OUT/Bramley.app"
mv "$WORK/notarized/Bramley.app" "$OUT/Bramley.app"
APP="$OUT/Bramley.app"

codesign -dvv "$APP" 2>"$OUT/codesign.txt"
grep -q "^Authority=Developer ID Application: " "$OUT/codesign.txt" || stop "FAIL: the app is not signed with a Developer ID."
grep -q "flags=.*runtime" "$OUT/codesign.txt" || stop "FAIL: the hardened runtime is off."
grep -q "^Timestamp=" "$OUT/codesign.txt" || stop "FAIL: the signature has no secure timestamp."
codesign --verify --deep --strict "$APP" || stop "FAIL: the signature does not verify."
xcrun stapler validate "$APP" >/dev/null || stop "FAIL: the ticket is not attached."

ZIP="Bramley-$VERSION-macos-arm64.zip"
rm -f "$OUT/$ZIP" "$OUT/$ZIP.sha256"
ditto -c -k --keepParent "$APP" "$OUT/$ZIP"
(cd "$OUT" && shasum -a 256 "$ZIP" >"$ZIP.sha256")

FRESH="$(mktemp -d "$OUT/fresh.XXXXXX")"
ditto -x -k "$OUT/$ZIP" "$FRESH"
xattr -w com.apple.quarantine "0083;$(printf '%x' "$(date +%s)");Safari;" "$FRESH/Bramley.app"
spctl -a -vvv -t exec "$FRESH/Bramley.app" 2>&1 | tee "$OUT/spctl.txt"
grep -q "source=Notarized Developer ID" "$OUT/spctl.txt" || stop "FAIL: macOS would not open a downloaded copy."
xcrun stapler validate "$FRESH/Bramley.app" >/dev/null || stop "FAIL: the unzipped copy lost its ticket."
[ "$("$FRESH/Bramley.app/Contents/MacOS/bramley" --version)" = "bramley $VERSION" ] || stop "FAIL: the unzipped copy does not start."
say "PASS: $OUT/$ZIP"
