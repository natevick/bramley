#!/bin/sh
set -eu
cd "$(dirname "$0")"
rm -rf out/shots
mkdir -p out/shots
../../pkg/build/window --shots out/shots "$@"
for f in top end; do
  [ "$(stat -c %s "out/shots/$f.png")" -gt 50000 ] || { echo "FAIL $f.png is nearly empty"; exit 1; }
done
if cmp -s out/shots/top.png out/shots/end.png; then echo "FAIL the top and the end look the same"; exit 1; fi
echo "PASS the top and the end of the list differ"
