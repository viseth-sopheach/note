#!/usr/bin/env bash
set -euo pipefail
required=(ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD); missing=()
for name in "${required[@]}"; do [[ -n "${!name:-}" ]] || missing+=("$name"); done
((${#missing[@]} == 0)) || { echo "::error::Missing Android signing secrets: ${missing[*]}; refusing debug-signed release."; exit 1; }
