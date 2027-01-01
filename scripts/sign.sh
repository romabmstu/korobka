#!/bin/bash
# Signs an app with the certificate of the project. macOS then treats every
# release as the same app and keeps the permissions given to it.
#
#   SIGNING_P12=<base64> SIGNING_PASSWORD=<password> scripts/sign.sh <Korobka.app>
set -euo pipefail

app="$1"
work="$(mktemp -d)"
keychain="$work/signing.keychain-db"
password="$(uuidgen)"
cleanup() {
  # Also takes it out of the search list.
  security delete-keychain "$keychain" 2>/dev/null || true
  rm -rf "${work:?}"
}
trap cleanup EXIT

printf '%s' "$SIGNING_P12" | base64 --decode > "$work/certificate.p12"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/certificate.p12" -k "$keychain" -P "$SIGNING_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
# codesign looks for private keys only in the search list.
# shellcheck disable=SC2046
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')

# From the inside out, because the outer signature covers the inner ones.
for item in "$app/Contents/MacOS/7zz" "$app/Contents/PlugIns/KorobkaFinder.appex" "$app"; do
  codesign --force --options runtime --timestamp=none --preserve-metadata=identifier,entitlements \
    --keychain "$keychain" --sign "Korobka Code Signing" "$item"
done
codesign --verify --deep --strict "$app"
[[ "$(codesign -d --requirements - "$app" 2>/dev/null)" == *certificate* ]]
