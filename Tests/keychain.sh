#!/bin/bash
set -euo pipefail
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
security default-keychain -d user -s "$kc"
security unlock-keychain -p "$password" "$kc"
unset password
GITPULSE_TEST_KEYCHAIN=1 "$1"
