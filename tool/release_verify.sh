#!/usr/bin/env bash
# release_verify.sh <apk> <version> <build>: right app, right version, signed with the owner's key.
# With any other key, Android would refuse to install it over the app people have.
set -euo pipefail
KEY=${EXPECTED_KEY:-6871b3110ea31d0b89fc7df9e760abdef421bfdaf9e69cbc2ccd24d0ee23b574}
tools=$(ls -d "${ANDROID_HOME:?}"/build-tools/* | sort -V | tail -1)
info=$("$tools/aapt2" dump badging "$1")
grep -q "^package: name='app.folio.folio' versionCode='$3' versionName='$2'" <<< "$info" || { echo "::error::Wrong app or version: $(head -1 <<< "$info" | cut -c1-120)"; exit 1; }
got=$("$tools/apksigner" verify --print-certs "$1" 2>/dev/null | sed -nE 's/.*certificate SHA-256 digest: ([0-9a-f]{64})$/\1/p' | sort -u)
[ "$got" = "$KEY" ] || { echo "::error::Signed with a different key ($got). Nothing is published."; exit 1; }
echo "OK: Auraq $2 ($3), signed with the owner's key"
