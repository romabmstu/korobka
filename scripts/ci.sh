#!/bin/bash
# The steps of the CI workflow, runnable on any Mac with Xcode and XcodeGen:
#
#   scripts/ci.sh engine|test|build|verify|walk|explain
#
# Every step keeps its log in report/, next to the screenshots.
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p report
products=build/Build/Products

engine() {
  scripts/build-engine.sh
}

run_tests() {
  swift test --package-path Packages/KorobkaKit
}

build() {
  command -v xcodegen >/dev/null || brew install --quiet xcodegen
  xcodegen generate
  for configuration in Debug Release; do
    xcodebuild -project Korobka.xcodeproj -scheme Korobka -configuration "$configuration" \
      -derivedDataPath build -destination 'generic/platform=macOS' \
      CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" -quiet build
  done
}

verify() {
  local app="$products/Release/Korobka.app"
  codesign --verify --deep --strict "$app"
  for binary in Korobka 7zz; do
    lipo "$app/Contents/MacOS/$binary" -verify_arch arm64 x86_64
  done
  # RAR support is compiled in, and the licenses travel with the app.
  local formats
  formats="$("$app/Contents/MacOS/7zz" i)"
  [[ "$formats" == *Rar5* ]]
  test -f "$app/Contents/Resources/licenses/7-Zip.txt"
  for language in en ru; do
    compgen -G "$app/Contents/Resources/$language.lproj/Localizable.strings*"
  done
  ditto -c -k --keepParent "$app" report/Korobka.zip
  du -sh "$app"
}

# Real windows and real files: packs, opens and repairs an archive, takes a
# picture of every screen.
walk() {
  KOROBKA_SNAPSHOTS="$PWD/report" "$products/Debug/Korobka.app/Contents/MacOS/Korobka" \
    -AppleLanguages '(ru)' -AppleLocale ru_RU &
  local pid=$! status=0
  (sleep 180; kill -9 "$pid" 2>/dev/null) &
  local guard=$!
  wait "$pid" || status=$?
  kill "$guard" 2>/dev/null || true
  cat report/log.txt || true
  return "$status"
}

# Logs need a sign-in; annotations are visible to everyone.
explain() {
  local text
  text="$(cat report/*.log report/log.txt 2>/dev/null |
    grep -aE 'error:|✘|failed|Fatal|recorded an issue' | sed "s#$PWD/##g" | sort -u | head -60 |
    sed 's/%/%25/g; s/\r//g' | awk '{printf "%s%%0A", $0}')" || true
  echo "::error title=What failed::${text:-no recognizable errors, see the log}"
}

case "${1:-}" in
  engine) engine 2>&1 | tee report/engine.log ;;
  test) run_tests 2>&1 | tee report/test.log ;;
  build) build 2>&1 | tee report/build.log ;;
  verify) verify 2>&1 | tee report/verify.log ;;
  walk) walk 2>&1 | tee report/walk.log ;;
  explain) explain ;;
  *) sed -n '2,6p' "$0"; exit 2 ;;
esac
