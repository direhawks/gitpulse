#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
app="$1"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS" "$tmp/AppIcon.iconset"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Icon.png --out "$tmp/AppIcon.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Icon.png --out "$tmp/AppIcon.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/AppIcon.iconset" -o "$res/AppIcon.icns"
cp assemble.sh Fonts/Poppins-Bold.ttf Fonts/OFL.txt "$res/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleName</key><string>GitPulse</string>
<key>CFBundleExecutable</key><string>GitPulse</string>
<key>CFBundleIdentifier</key><string>dk.direhawks.GitPulse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>CFBundleVersion</key><string>0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
version=$(cat VERSION)
[[ "$version" =~ ^[0-9]+[.][0-9]+([.][0-9]+)?$ ]]
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
bin="$app/Contents/MacOS/GitPulse"
architectures=("$(uname -m)")
if [[ "${2:-}" == universal ]]; then architectures=(arm64 x86_64); fi
bins=()
for cpu in "${architectures[@]}"; do
  xcrun swiftc -swift-version 5 -parse-as-library -O -target "$cpu-apple-macos13.0" ./*.swift -o "$tmp/$cpu"
  bins+=("$tmp/$cpu")
done
if [[ "${#bins[@]}" == 1 ]]; then
  mv "${bins[0]}" "$bin"
else
  lipo -create "${bins[@]}" -output "$bin"
  lipo "$bin" -verify_arch arm64 x86_64
fi
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --deep "$app"
