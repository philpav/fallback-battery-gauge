#!/bin/sh
# Builds the installable module zip into dist/.
# Reproducible: fixed timestamps (UTC), fixed permissions, sorted entries, no extra attributes.
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version=//p' module/module.prop)
out="$PWD/dist/fallback-battery-gauge-v$version.zip"
mkdir -p dist
rm -f "$out"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R module/. "$stage/"
export TZ=UTC
find "$stage" -type d -exec chmod 755 {} +
find "$stage" -type f -exec chmod 644 {} +
find "$stage" -exec touch -h -t 202601010000 {} +
(cd "$stage" && find . -type f ! -name .DS_Store | sed 's|^\./||' | LC_ALL=C sort | zip -X -D -q "$out" -@)
echo "$out"
