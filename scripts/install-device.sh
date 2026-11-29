#!/bin/sh
# Builds the module and installs it on the connected, rooted phone with ksud
# (BakaSU/KernelSU). The new version takes effect after the next reboot.
set -eu
cd "$(dirname "$0")/.."
zip=$(sh scripts/build.sh)
tmp=/data/local/tmp/fallback-battery-gauge.zip
adb push "$zip" "$tmp" >/dev/null
printf '%s\n' "/data/adb/ksud module install $tmp; rm -f $tmp" | adb shell su
