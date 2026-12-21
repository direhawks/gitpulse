#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/stage/GitPulse.app"
mkdir -p out
res="$app/Contents/Resources"
bash assemble.sh "$app" universal
"$app/Contents/MacOS/GitPulse" --smoke-test
xcrun swiftc -swift-version 5 GitHub.swift Activity.swift Updates.swift KeychainAccess.swift Tests/main.swift -o "$tmp/tests"
if [[ "${CI:-}" == true ]]; then bash Tests/keychain.sh "$tmp/tests"; else "$tmp/tests"; fi
if [[ "${CI:-}" == true ]]; then
  mkdir -p "$tmp/test"
  ditto "$app" "$tmp/test/GitPulse.app"
  "$tmp/tests" "$(cat VERSION)" "$tmp/test/GitPulse.app"
  codesign --verify --deep --strict "$tmp/test/GitPulse.app"
fi
test ! -e out/GitPulse.app
mv "$app" out/
res=out/GitPulse.app/Contents/Resources
if [[ "${PREVIEW:-0}" == 1 ]]; then
  xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" -D SNAPSHOT *.swift Tests/Snapshot.swift -o "$tmp/preview"
  "$tmp/preview" "$res/AppIcon.icns"
  mkdir -p docs
  mv out/preview.png docs/overview.png
  mv out/settings.png docs/settings.png
  mv out/actions.png docs/actions.png
  rm out/pulls.png
fi
