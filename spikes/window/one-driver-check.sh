#!/bin/bash
set -u
cd "$(dirname "$0")" || exit 1
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cat >"$dir/main.c" <<'C'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
int32_t bcomb_one_driver(const char *drm);
int main(int argc, char **argv) {
    int32_t r = bcomb_one_driver(argv[1]);
    const char *set = getenv("VK_LOADER_DRIVERS_SELECT");
    printf("%d %s\n", r, set ? set : "unset");
}
C
clang-19 -std=gnu11 -Wall -O2 "$dir/main.c" ../../pkg/apps/combined/c/one_driver.c -o "$dir/check" || exit 1
node() { mkdir -p "$dir/$1/$2/device"; ln -s "/bus/pci/drivers/$3" "$dir/$1/$2/device/driver"; }
node amd renderD128 amdgpu
node hybrid renderD128 amdgpu
node hybrid renderD129 nvidia
node twins renderD128 amdgpu
node twins renderD129 amdgpu
node unknown renderD128 powervr
node missing renderD128 nvidia
mkdir "$dir/empty"
bad=0
expect() {
  want=$1 what=$2
  shift 2
  got=$("$@" 2>/dev/null)
  if [ "$got" = "$want" ]; then echo "PASS $what: $got"; else echo "FAIL $what: wanted '$want', got '$got'"; bad=1; fi
}
if [ -e /dev/dri/renderD128 ]; then
  expect "1 *radeon_icd*" "one AMD GPU" "$dir/check" "$dir/amd"
  expect "1 *radeon_icd*" "two AMD GPUs" "$dir/check" "$dir/twins"
  expect "1 *radeon_icd*" "this machine" "$dir/check" /sys/class/drm
else
  expect "-1 unset" "the driver finds no GPU, so the normal loader is used" "$dir/check" "$dir/amd"
fi
expect "0 unset" "two different GPUs" "$dir/check" "$dir/hybrid"
expect "0 unset" "a driver we do not know" "$dir/check" "$dir/unknown"
expect "0 unset" "no GPU" "$dir/check" "$dir/empty"
expect "0 unset" "no such folder" "$dir/check" "$dir/nowhere"
expect "-1 unset" "a driver whose Vulkan files are not installed" "$dir/check" "$dir/missing"
expect "0 *lvp*" "the user already chose" env VK_LOADER_DRIVERS_SELECT='*lvp*' "$dir/check" "$dir/amd"
exit $bad
