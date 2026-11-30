#!/bin/sh
# Checks commits, tags and (with --releases) release notes for personal data before publishing.
# The search pattern never lives in the repo: pass it as PERSONAL_PATTERN (extended regex, case-insensitive).
#   PERSONAL_PATTERN='…' sh scripts/check-personal-data.sh [--releases] [rev...]
# Exit 0 + "OK" when clean, 1 with one "HIT <where>: <what>" line per finding, 2 on usage errors.
set -u
NAME=philpav
EMAIL=1005481+philpav@users.noreply.github.com
[ -n "${PERSONAL_PATTERN:-}" ] || { echo "PERSONAL_PATTERN is not set" >&2; exit 2; }
releases=0
if [ "${1:-}" = --releases ]; then releases=1; shift; fi
[ $# -gt 0 ] || set -- --branches --tags
cd "$(dirname "$0")/.." || exit 2

hits=$(mktemp)
trap 'rm -f "$hits"' EXIT
hit() { echo "HIT $1: $2" >> "$hits"; }

# 1. author and committer of every commit
git log --format='%h%x09%an%x09%ae%x09%cn%x09%ce' "$@" |
while IFS="$(printf '\t')" read -r h an ae cn ce; do
  [ "$an" = "$NAME" ] && [ "$ae" = "$EMAIL" ] || hit "commit $h" "author $an <$ae>"
  [ "$cn" = "$NAME" ] && [ "$ce" = "$EMAIL" ] || hit "commit $h" "committer $cn <$ce>"
done

# 2. tagger of every annotated tag
git for-each-ref refs/tags --format='%(refname:short)%09%(objecttype)%09%(taggername)%09%(taggeremail)' |
while IFS="$(printf '\t')" read -r t ty tn te; do
  [ "$ty" = tag ] || continue
  [ "$tn" = "$NAME" ] && [ "$te" = "<$EMAIL>" ] || hit "tag $t" "tagger $tn $te"
done

# 3. commit and tag messages
git log --format='%h %B' "$@" | grep -i -E -- "$PERSONAL_PATTERN" | while read -r l; do hit "message" "$l"; done
git for-each-ref refs/tags --format='%(refname:short) %(contents)' | grep -i -E -- "$PERSONAL_PATTERN" |
  while read -r l; do hit "tag message" "$l"; done

# 4. file contents of every commit
# shellcheck disable=SC2046  # one argument per revision
git grep -I -i -E -l -- "$PERSONAL_PATTERN" $(git rev-list "$@") 2>/dev/null | while read -r l; do hit "file" "$l"; done

# 5. release notes
if [ $releases = 1 ]; then
  for t in $(gh release list --json tagName --jq '.[].tagName'); do
    gh release view "$t" --json body,name --jq '.name + " " + .body' | grep -i -E -q -- "$PERSONAL_PATTERN" && hit "release $t" "notes"
  done
fi

if [ -s "$hits" ]; then sort -u "$hits"; exit 1; fi
echo OK
