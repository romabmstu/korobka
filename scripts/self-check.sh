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
codesign --force --deep --sign - "$copy" >"$shots/launch.log" 2>&1

# Through LaunchServices, so that the app becomes active and its windows look
# the way people see them.
open -n -W --env KOROBKA_SNAPSHOTS="$shots" --stderr "$shots/launch.log" "$copy" \
  --args -AppleLanguages '(ru)' -AppleLocale ru_RU &
opener=$!
(sleep 240 && pkill -9 -f "$copy") >/dev/null 2>&1 &
guard=$!
wait "$opener"
kill "$guard" 2>/dev/null

if [[ "$(tail -n 1 "$shots/log.txt" 2>/dev/null)" == finished ]]; then
  echo "Self-check passed"
else
  echo "warning: self-check failed: $(tail -n 1 "$shots/log.txt" 2>/dev/null)"
fi
exit 0
