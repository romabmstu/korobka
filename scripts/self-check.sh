#!/bin/bash
# Build phase. On CI it starts the freshly built Debug app, which walks through
# its screens with sample files and saves pictures and a log to shots/.
# Does nothing on a developer's Mac and in Release builds.
set -uo pipefail

[[ "${CI:-}" == true && "${CONFIGURATION:-}" == Debug ]] || exit 0

shots="$SRCROOT/shots"
rm -rf "$shots"
mkdir -p "$shots"

# Xcode signs the app after this phase, and unsigned code does not start on
# Apple silicon. A signed copy does.
copy="$(mktemp -d)/$FULL_PRODUCT_NAME"
ditto "$BUILT_PRODUCTS_DIR/$FULL_PRODUCT_NAME" "$copy"
codesign --force --deep --preserve-metadata=entitlements --sign - "$copy" >"$shots/launch.log" 2>&1

# Whether macOS accepts the Finder menu.
extension="$copy/Contents/PlugIns/KorobkaFinder.appex"
{
  codesign -d --entitlements - "$extension"
  pluginkit -a "$extension"
  sleep 2
  pluginkit -m -v -i io.github.romabmstu.Korobka.Finder
} >"$shots/finder.log" 2>&1

# Through LaunchServices, so that the app becomes active and its windows look
# the way people see them. The app may not record the screen, but this shell
# may: the app leaves the number of a window in <name>.window and waits.
open -n --env KOROBKA_SNAPSHOTS="$shots" --env KOROBKA_CAMERA=1 --stderr "$shots/launch.log" "$copy" \
  --args -AppleLanguages '(ru)' -AppleLocale ru_RU

result=
deadline=$((SECONDS + 240))
while ((SECONDS < deadline)); do
  for request in "$shots"/*.window; do
    [[ -e "$request" ]] || continue
    screencapture -x -o -l"$(cat "$request")" "${request%.window}.png"
    rm -f "$request"
  done
  result="$(tail -n 1 "$shots/log.txt" 2>/dev/null)"
  [[ "$result" == finished || "$result" == failed:* ]] && break
  sleep 0.2
done
pkill -9 -f "$copy"

if [[ "$result" == finished ]]; then
  echo "Self-check passed"
else
  echo "warning: self-check failed: ${result:-the app did not start}"
fi
exit 0
