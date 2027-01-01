#!/bin/bash
# Makes the files of a release: a disk image with a link to Applications, and an
# archive with its signed description for installed copies.
#
#   UPDATE_KEY=<base64> scripts/package.sh <Korobka.app> <out-dir>
set -euo pipefail

app="$1"; out="$2"
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$out"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

codesign --verify --deep --strict "$app"
extension="$app/Contents/PlugIns/KorobkaFinder.appex"
for binary in "$app/Contents/MacOS/Korobka" "$app/Contents/MacOS/7zz" "$extension/Contents/MacOS/KorobkaFinder"; do
  lipo "$binary" -verify_arch arm64 x86_64
done
entitlements() { codesign -d --entitlements - "$1" 2>/dev/null; }
# macOS ignores an extension without a sandbox.
[[ "$(entitlements "$extension")" == *app-sandbox* ]]
# Lets other processes read the memory of the app.
for bundle in "$app" "$extension"; do
  [[ "$(entitlements "$bundle")" != *get-task-allow* ]]
done

designed() {
  python3 -m venv "$work/venv" &&
    "$work/venv/bin/pip" install --quiet dmgbuild==1.6.5 ds-store==1.3.1 mac-alias==2.2.2 &&
    tiffutil -cathidpicheck "$root/scripts/dmg/background.png" "$root/scripts/dmg/background@2x.png" \
      -out "$work/background.tiff" &&
    "$work/venv/bin/dmgbuild" -s "$root/scripts/dmg/settings.py" -D app="$app" \
      -D background="$work/background.tiff" Korobka "$out/Korobka.dmg"
}

# Fallback without a background picture.
plain() {
  mkdir -p "$work/Korobka"
  ditto "$app" "$work/Korobka/Korobka.app"
  ln -s /Applications "$work/Korobka/Applications"
  for attempt in 1 2 3; do
    # hdiutil occasionally reports "Resource busy" on CI runners.
    hdiutil create -volname Korobka -srcfolder "$work/Korobka" -fs HFS+ -format UDZO -ov "$out/Korobka.dmg" && return
    sleep $((attempt * 5))
  done
  return 1
}

sound() {
  local mount="$work/mount" status=0
  mkdir -p "$mount"
  hdiutil verify "$out/Korobka.dmg" || return 1
  hdiutil attach "$out/Korobka.dmg" -nobrowse -readonly -mountpoint "$mount" || return 1
  codesign --verify --deep --strict "$mount/Korobka.app" || status=1
  [[ -L "$mount/Applications" ]] || status=1
  hdiutil detach "$mount" -force || true
  return $status
}

if ! { designed && sound; }; then
  echo "::warning title=Plain disk image::dmgbuild failed, the image has no background"
  plain
  sound
fi
(cd "$out" && shasum -a 256 Korobka.dmg > Korobka.dmg.sha256)

ditto -c -k --keepParent "$app" "$out/Korobka.zip"
swift run --package-path "$root/Packages/KorobkaKit" sign-update "$out/Korobka.zip" "$app" "$out/update.json"
