#!/bin/bash
# Puts a built app into a disk image with a link to Applications.
#
#   scripts/package.sh <Korobka.app> <out-dir>
set -euo pipefail

app="$1"; out="$2"
mkdir -p "$out"
codesign --verify --deep --strict "$app"

root="$(mktemp -d)"
trap 'rm -rf "${root:?}"' EXIT
ditto "$app" "$root/Korobka/Korobka.app"
ln -s /Applications "$root/Korobka/Applications"

for attempt in 1 2 3; do
  # hdiutil occasionally reports "Resource busy" on CI runners.
  if hdiutil create -volname Korobka -srcfolder "$root/Korobka" -fs HFS+ -format UDZO -ov "$out/Korobka.dmg"; then
    break
  fi
  sleep $((attempt * 5))
done
hdiutil verify "$out/Korobka.dmg"
(cd "$out" && shasum -a 256 Korobka.dmg > Korobka.dmg.sha256)
