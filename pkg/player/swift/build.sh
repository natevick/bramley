#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$here/lib"
xcrun swiftc -emit-library -static -parse-as-library -swift-version 5 -O -wmo -module-name BramleyMusicKit \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos15.0 \
  -o "$here/lib/libbramley_musickit.a" "$here/MusicKitPlayer.swift"
