#!/usr/bin/env bash
set -euo pipefail
key="$RUNNER_TEMP/release-key.jks"; trap 'rm -f "$key" "$RUNNER_TEMP/key.properties" android/key.properties' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$key"
cat > android/key.properties <<PROPERTIES
storePassword=${ANDROID_KEYSTORE_PASSWORD}
keyPassword=${ANDROID_KEY_PASSWORD}
keyAlias=${ANDROID_KEY_ALIAS}
storeFile=${key}
PROPERTIES
flutter build apk --release
flutter build appbundle --release
