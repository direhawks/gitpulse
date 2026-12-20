#!/bin/bash
# Sign only the already tested release package, using an isolated keychain.
set -euo pipefail
umask 077
: "${GITPULSE_P12:?Missing certificate}" "${GITPULSE_P12_PASSWORD:?Missing password}" "${GITPULSE_CERT_SHA256:?Missing public fingerprint}"
zip=$1
tmp=$(mktemp -d)
kc="$tmp/signing.keychain-db"
original=()
while IFS= read -r line; do original+=("$line"); done < <(security list-keychains -d user | sed 's/^ *"//;s/"$//')
cleanup() {
  security list-keychains -d user -s "${original[@]}" || true
  security delete-keychain "$kc" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
app="$tmp/GitPulse.app"
ditto -x -k "$zip" "$tmp"
printf '%s' "$GITPULSE_P12" | base64 -D > "$tmp/signing.p12"
unset GITPULSE_P12
pass=$(openssl rand -hex 32)
security create-keychain -p "$pass" "$kc"
security list-keychains -d user -s "$kc" "${original[@]}"
security unlock-keychain -p "$pass" "$kc"
echo "Import PKCS12"
security import "$tmp/signing.p12" -k "$kc" -P "$GITPULSE_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
unset GITPULSE_P12_PASSWORD
rm "$tmp/signing.p12"
echo "Set signing access"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$kc" >/dev/null
unset pass
echo "Read certificate"
security find-certificate -a -p "$kc" > "$tmp/cert.pem"
openssl x509 -in "$tmp/cert.pem" -outform DER -out "$tmp/cert.der"
hash=$(shasum -a 256 "$tmp/cert.der" | cut -d' ' -f1)
test "$hash" = "$GITPULSE_CERT_SHA256" || { echo "Wrong signing certificate"; exit 1; }
identity=$(shasum -a 1 "$tmp/cert.der" | cut -d' ' -f1)
identity=$(printf "%s" "$identity" | tr a-f A-F)
security find-identity -p codesigning "$kc"
/usr/libexec/PlistBuddy -c "Add :GitPulseSigner string $hash" "$app/Contents/Info.plist"
req="identifier \"dk.direhawks.GitPulse\" and certificate leaf = H\"$identity\""
echo "Sign package"
codesign --force --keychain "$kc" --sign "$identity" --timestamp=none --options runtime -r="designated => $req" "$app"
codesign --verify --strict -R="$req" "$app"
codesign -d --extract-certificates "$tmp/leaf" "$app"
cmp "$tmp/leaf0" "$tmp/cert.der"
ditto -c -k --keepParent --norsrc "$app" "$tmp/release.zip"
mv "$tmp/release.zip" "$zip"
echo 'Verified GitPulse release signature'
