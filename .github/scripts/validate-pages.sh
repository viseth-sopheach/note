#!/usr/bin/env bash
set -euo pipefail
site="${1:?site directory required}"; repo="$(printf '%s' "$REPOSITORY" | tr '[:upper:]' '[:lower:]')"; owner="${repo%%/*}"; name="${repo#*/}"; base="https://${owner}.github.io/${name}"
[[ -f "$site/Viseth.ipa" && -f "$site/manifest.plist" && -f "$site/index.html" ]] || { echo '::error::Pages site missing required files.'; exit 1; }
manifest_url="$base/manifest.plist"; ipa_url="$base/Viseth.ipa"
[[ "$manifest_url" == https://* && "$ipa_url" == https://* ]] || { echo '::error::Manifest and IPA URLs must use HTTPS.'; exit 1; }
[[ "$(stat -f '%z' "$site/Viseth.ipa")" -lt 100000000 ]] || { echo '::error::IPA must be under 100 MB for Pages installation.'; exit 1; }
/usr/libexec/PlistBuddy -c 'Print :items:0:assets:0:url' "$site/manifest.plist" | grep -Fxq "$ipa_url" || { echo '::error::Manifest IPA URL must match repository HTTPS Pages URL.'; exit 1; }
manifest_bundle="$(/usr/libexec/PlistBuddy -c 'Print :items:0:metadata:bundle-identifier' "$site/manifest.plist")"
ditto -x -k "$site/Viseth.ipa" "$RUNNER_TEMP/pages-verify"
ipa_bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$RUNNER_TEMP/pages-verify/Payload/Runner.app/Info.plist")"
[[ "$manifest_bundle" == "$ipa_bundle" ]] || { echo '::error::Manifest bundle ID differs from IPA.'; exit 1; }
grep -Fq "itms-services://?action=download-manifest&amp;url=${manifest_url}" "$site/index.html" || { echo '::error::Install page manifest URL is invalid.'; exit 1; }
