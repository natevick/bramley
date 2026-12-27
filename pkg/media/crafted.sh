#!/bin/sh
cd "$(dirname "$0")" || exit 1
limit_256_mib=268435456
src=$(mktemp -d) || exit 1
trap 'rm -rf "$src"' EXIT
echo 'Package { name: "media", toolchain: "0.0.21", caps: [] }' > "$src/package.blood"
cp mp4.blood "$src/"
for f in mp4 source_buffer crafted; do cp "${f}_tests.blood" "$src/${f}_cases.blood"; done
cd "$src" || exit 1
bad=0
for case in empty runs fragments; do
  blood build "media.crafted_$case" -o "crafted_$case" >/dev/null || exit 1
  prlimit --as=$limit_256_mib "./crafted_$case"
  code=$?
  echo "crafted_$case exit=$code"
  [ "$code" = 0 ] || bad=1
done
exit $bad
