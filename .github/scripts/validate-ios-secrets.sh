#!/usr/bin/env bash
set -euo pipefail
required=(P12_BASE64 P12_PASSWORD APP_PROFILE_BASE64 EXT_PROFILE_BASE64 TEAM_ID)
missing=()
for name in "${required[@]}"; do
  [[ -n "${!name:-}" ]] || missing+=("$name")
done
if ((${#missing[@]})); then echo "::error::Missing signing secrets: ${missing[*]}" >&2; exit 1; fi
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo '::error::TEAM_ID must be 10 uppercase letters or digits.'; exit 1; }
for name in P12_BASE64 APP_PROFILE_BASE64 EXT_PROFILE_BASE64; do
  printf '%s' "${!name}" | base64 -D >/dev/null || { echo "::error::$name is invalid Base64."; exit 1; }
done
echo "::add-mask::$TEAM_ID"
