#!/usr/bin/env bash
# Writes the signing key from KEYSTORE_BASE64 and KEY_PROPERTIES into the folder $1, for the build only.
set -euo pipefail
umask 077
mkdir -p "$1"
printf '%s' "$KEYSTORE_BASE64" | tr -d ' \r\n\t' | base64 -d > "$1/auraaq-release.jks" || { echo "::error::KEYSTORE_BASE64 is not valid. Copy it again from the helper page."; exit 1; }
printf '%s\n' "$KEY_PROPERTIES" | tr -d '\r' | grep -vE '^[[:space:]]*storeFile[[:space:]]*=' > "$1/key.properties" || true
echo "storeFile=auraaq-release.jks" >> "$1/key.properties"
for k in storePassword keyPassword keyAlias; do
  grep -qE "^[[:space:]]*$k[[:space:]]*=[[:space:]]*[^[:space:]]" "$1/key.properties" || { echo "::error::KEY_PROPERTIES has no $k. Paste the whole key.properties file."; exit 1; }
done
