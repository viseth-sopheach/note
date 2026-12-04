#!/usr/bin/env bash
set -euo pipefail
[[ -z "${IOS_KEYCHAIN:-}" ]] || security delete-keychain "$IOS_KEYCHAIN" 2>/dev/null || true
rm -f "$RUNNER_TEMP/signing.p12" "$RUNNER_TEMP/APP.mobileprovision" "$RUNNER_TEMP/EXT.mobileprovision" "$RUNNER_TEMP/APP.plist" "$RUNNER_TEMP/EXT.plist" "$RUNNER_TEMP/ExportOptions.plist"
if [[ -f "$RUNNER_TEMP/viseth-installed-profiles.txt" ]]; then
  while IFS= read -r profile; do rm -f "$profile"; done < "$RUNNER_TEMP/viseth-installed-profiles.txt"
  rm -f "$RUNNER_TEMP/viseth-installed-profiles.txt"
fi
