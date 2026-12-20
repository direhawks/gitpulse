#!/bin/bash
set -euo pipefail
umask 077
dir=$(mktemp -d)
kc="$dir/isolated.keychain-db"
prior=$(security default-keychain -d user | sed 's/^ *"//;s/"$//')
cleanup() {
  security default-keychain -d user -s "$prior" || true
  security delete-keychain "$kc" >/dev/null 2>&1 || true
  rm -rf "$dir"
}
trap cleanup EXIT
password=$(openssl rand -hex 24)
security create-keychain -p "$password" "$kc"
security unlock-keychain -p "$password" "$kc"
security default-keychain -d user -s "$kc"
unset password
cp "$1" "$dir/test.zip"
export GITPULSE_P12_PASSWORD=$(openssl rand -hex 18)
cat > "$dir/cfg" <<'CFG'
[req]
prompt=no
distinguished_name=dn
x509_extensions=ext
[dn]
CN=GitPulse Signing
[ext]
basicConstraints=critical,CA:TRUE
keyUsage=critical,digitalSignature,keyCertSign
extendedKeyUsage=codeSigning
CFG
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -config "$dir/cfg" -keyout "$dir/key" -out "$dir/cert" 2>/dev/null
openssl pkcs12 -export -name "GitPulse Signing" -in "$dir/cert" -inkey "$dir/key" -out "$dir/test.p12" -passout env:GITPULSE_P12_PASSWORD -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1
export GITPULSE_P12=$(base64 -i "$dir/test.p12")
export GITPULSE_CERT_SHA256=$(openssl x509 -in "$dir/cert" -outform DER | shasum -a 256 | cut -d' ' -f1)
bash sign.sh "$dir/test.zip"
ditto -x -k "$dir/test.zip" "$dir/check"
"$dir/check/GitPulse.app/Contents/MacOS/GitPulse" --smoke-test
cp "$1" "$dir/next.zip"
bash sign.sh "$dir/next.zip" "$dir/test.zip"
ditto -x -k "$dir/next.zip" "$dir/next"
relative=GitPulse.app/Contents/XPCServices/dk.direhawks.GitPulse.Vault.xpc/Contents/MacOS/Vault
cmp "$dir/check/$relative" "$dir/next/$relative"
echo "Vault binary continuity OK"
