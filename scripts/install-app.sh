#!/bin/sh
# Installs the status bar app on the connected, rooted phone and allows its notifications.
# Without an argument it downloads the APK artifact of the latest successful CI run of the
# current branch.
set -eu
cd "$(dirname "$0")/.."
P=io.github.philpav.fallbackbatterygauge
apk=${1:-}
if [ -z "$apk" ]; then
  branch=$(git rev-parse --abbrev-ref HEAD)
  run=$(gh run list --workflow ci.yml --branch "$branch" --status success --limit 1 --json databaseId --jq '.[0].databaseId')
  [ -n "$run" ] || { echo "no successful CI run for $branch" >&2; exit 1; }
  rm -rf dist/app-apk
  gh run download "$run" -n app-apk -D dist/app-apk
  apk=$(find dist/app-apk -name '*.apk' | head -1)
fi
adb install -r "$apk"
# The app has no UI and is never "used": keep Android from revoking its permission when unused.
printf '%s\n' "pm grant $P android.permission.POST_NOTIFICATIONS; appops set $P AUTO_REVOKE_PERMISSIONS_IF_UNUSED ignore" | adb shell su
echo "installed: $apk"
