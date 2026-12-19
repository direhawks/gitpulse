#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/stage/GitPulse.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS" "$tmp/AppIcon.iconset" out
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Icon.png --out "$tmp/AppIcon.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Icon.png --out "$tmp/AppIcon.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/AppIcon.iconset" -o "$res/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>GitPulse</string>
<key>CFBundleExecutable</key><string>GitPulse</string>
<key>CFBundleIdentifier</key><string>dk.direhawks.GitPulse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 GitHub.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
bin="$app/Contents/MacOS/GitPulse"
for cpu in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -parse-as-library -O -target "$cpu-apple-macos13.0" *.swift -o "$tmp/$cpu"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$bin"
lipo "$bin" -verify_arch arm64 x86_64
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --verbose "$app"
"$bin" --smoke-test
ln -s /Applications "$tmp/stage/Applications"
dmg=out/GitPulse-1.1.dmg
hdiutil create -quiet -ov -format UDZO -volname GitPulse -srcfolder "$tmp/stage" "$dmg"
hdiutil verify "$dmg"
hdiutil attach -nobrowse -readonly -mountpoint "$tmp/mounted" "$dmg"
trap 'hdiutil detach "$tmp/mounted" || true; rm -rf "$tmp"' EXIT
codesign --verify --strict "$tmp/mounted/GitPulse.app"
"$tmp/mounted/GitPulse.app/Contents/MacOS/GitPulse" --smoke-test
test -L "$tmp/mounted/Applications"
shasum -a 256 "$dmg"
