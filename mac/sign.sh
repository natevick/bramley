#!/bin/sh
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$SRC/../out/app}"
READY="${2:-}"
DRY="${BRAMLEY_SIGN_DRY:-}"
BUNDLE_ID="codes.vick.bramley"
say() { printf '%s\n' "$1"; }
if [ -n "$READY" ]; then
  [ -d "$READY" ] || { say "No app at $READY."; exit 1; }
  mkdir -p "$OUT"
else
  [ -x "$OUT/bramley-release" ] || { say "No built app at $OUT/bramley-release."; exit 1; }
fi
OUT="$(cd "$OUT" && pwd)"

IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "Apple Development: .*"$/\1/p' | head -n1)"
[ -n "$IDENTITY" ] || { say "No Apple Development certificate is visible. Run this in Terminal on the Mac's own screen."; exit 1; }
TEAM="$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p')"
[ -n "$TEAM" ] || { say "The certificate names no developer team."; exit 1; }

DEVICE="$(system_profiler SPHardwareDataType | sed -n 's/.*Provisioning UDID: //p')"
[ -n "$DEVICE" ] || { say "macOS does not give this Mac's device id."; exit 1; }

find_profile() {
  for file in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.provisionprofile "$HOME/Library/MobileDevice/Provisioning Profiles"/*.provisionprofile; do
    [ -f "$file" ] || continue
    TEXT="$(security cms -D -i "$file" 2>/dev/null || true)"
    if printf '%s' "$TEXT" | grep -qF ".$BUNDLE_ID<" && printf '%s' "$TEXT" | grep -qF "<string>$DEVICE</string>"; then
      printf '%s' "$file"
      return
    fi
  done
}

PROFILE="$(find_profile)"
if [ -z "$PROFILE" ]; then
  WORK="$(mktemp -d "$SRC/../tmp/stub.XXXXXX")"
  trap 'rm -rf "$WORK"' EXIT
  mkdir "$WORK/BramleyStub.xcodeproj"
  sed "s/@TEAM@/$TEAM/" "$SRC/mac/stub.pbxproj" >"$WORK/BramleyStub.xcodeproj/project.pbxproj"
  cp "$SRC/mac/stub.entitlements" "$WORK/Stub.entitlements"
  echo 'print("stub")' >"$WORK/main.swift"
  if [ -n "$DRY" ]; then
    set -- CODE_SIGNING_ALLOWED=NO
  else
    say "Asking Apple for a Mac profile for $BUNDLE_ID. This adds this Mac to your developer account."
    set -- -allowProvisioningUpdates -allowProvisioningDeviceRegistration
  fi
  if ! (cd "$WORK" && xcodebuild -project BramleyStub.xcodeproj -scheme BramleyStub -configuration Debug -destination "platform=macOS,id=$DEVICE" -derivedDataPath "$WORK/build" "$@" build) >"$OUT/profile.log" 2>&1; then
    say "Apple gave no profile. The reasons:"
    grep -E "error:" "$OUT/profile.log" | sort -u | head -8
    exit 1
  fi
  [ -z "$DRY" ] || { say "dry run: the stub project builds; nothing was sent to Apple"; exit 0; }
  PROFILE="$(find_profile)"
  [ -n "$PROFILE" ] || { say "Xcode built, but saved no profile for $BUNDLE_ID that covers this Mac."; exit 1; }
fi
[ -z "$DRY" ] || { say "dry run: a profile is already there"; exit 0; }

if [ -n "$READY" ]; then
  rm -rf "$OUT/Bramley.app"
  cp -R "$READY" "$OUT/Bramley.app"
  cp "$PROFILE" "$OUT/Bramley.app/Contents/embedded.provisionprofile"
  security cms -D -i "$PROFILE" >"$OUT/profile.plist"
  plutil -extract Entitlements xml1 -o "$OUT/entitlements.plist" "$OUT/profile.plist"
  codesign --force --options runtime --entitlements "$OUT/entitlements.plist" --sign "$IDENTITY" "$OUT/Bramley.app"
  rm -f "$OUT/profile.plist" "$OUT/entitlements.plist"
else
  BRAMLEY_BIN="$OUT/bramley-release" BRAMLEY_SIGN_IDENTITY="$IDENTITY" BRAMLEY_PROVISION_PROFILE="$PROFILE" sh "$SRC/mac/bundle.sh" "$OUT" >/dev/null
fi
codesign -dv "$OUT/Bramley.app" 2>&1 | grep -q "TeamIdentifier=$TEAM" || { say "The app was signed, but not by your team."; exit 1; }
"$OUT/Bramley.app/Contents/MacOS/bramley" --version >/dev/null 2>&1 || { say "The app is signed, but macOS refuses to start it."; exit 1; }
say "SIGNED, and macOS starts it: $OUT/Bramley.app"
