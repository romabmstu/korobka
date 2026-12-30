#!/bin/bash
# Builds the bundled 7-Zip from its official source into Vendor/7zip/bin/7zz:
# a universal binary for Apple silicon and Intel.
#
# The source is pinned to a commit, so a moved tag or a tampered download stops
# the build. One small patch adds legacy Windows code pages, see
# Vendor/7zip/README.md.
set -euo pipefail

version=26.07
commit=c1cca6e5e2f62b5db537c5ab7c2d918e6718cc9b

root="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$root/Vendor/7zip"
stamp="$commit $(shasum -a 256 "$vendor/code-pages.patch" | cut -d' ' -f1)"

if [[ -x "$vendor/bin/7zz" && "$(cat "$vendor/bin/stamp" 2>/dev/null)" == "$stamp" ]]; then
  echo "7-Zip $version is already built"
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$version" https://github.com/ip7z/7zip "$work/7zip"
actual="$(git -C "$work/7zip" rev-parse HEAD)"
if [[ "$actual" != "$commit" ]]; then
  echo "Tag $version points to $actual, expected $commit" >&2
  exit 1
fi
git -C "$work/7zip" apply "$vendor/code-pages.patch"

cd "$work/7zip/CPP/7zip/Bundles/Alone2"
jobs="$(sysctl -n hw.ncpu)"
for arch in arm64 x64; do
  # iconv is a separate library on macOS.
  make -s -j "$jobs" -f "../../cmpl_mac_$arch.mak" LIB2="-lpthread -ldl -liconv" >"$work/$arch.log" 2>&1 ||
    { tail -n 40 "$work/$arch.log" >&2; exit 1; }
done

mkdir -p "$vendor/bin"
lipo -create "b/m_arm64/7zz" "b/m_x64/7zz" -output "$vendor/bin/7zz"
strip -x "$vendor/bin/7zz"
codesign --force --options runtime --sign - "$vendor/bin/7zz"
echo "$stamp" > "$vendor/bin/stamp"
"$vendor/bin/7zz" | sed -n 2p
