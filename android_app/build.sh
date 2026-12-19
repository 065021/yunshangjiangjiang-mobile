#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")" && pwd)"
test_out="$(mktemp -d)"
trap 'rm -rf -- "$test_out"' EXIT
javac -encoding UTF-8 -d "$test_out" \
  "$root/app/src/main/java/cn/campus/jiangjiang/NetworkAddress.java" \
  "$root/tests/NetworkAddressTest.java"
java -cp "$test_out" cn.campus.jiangjiang.NetworkAddressTest
gradle -p "$root" --no-daemon assembleDebug
dist_dir="$root/../dist/Android"
mkdir -p -- "$dist_dir"
cp -- "$root/app/build/outputs/apk/debug/app-debug.apk" "$dist_dir/云上江江-Android.apk"
sha256sum -- "$dist_dir/云上江江-Android.apk"
