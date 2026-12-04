#!/usr/bin/env bash
set -euo pipefail
ipa="$(find build/ios/ipa -maxdepth 1 -name '*.ipa' -print -quit)"
[[ -n "$ipa" ]] || { echo '::error::No IPA was produced.'; exit 1; }
mkdir -p "$RUNNER_TEMP/ipa-check"
ditto -x -k "$ipa" "$RUNNER_TEMP/ipa-check"
app="$RUNNER_TEMP/ipa-check/Payload/Runner.app"
ext="$app/PlugIns/ShareExtension.appex"
for bundle in "$app" "$ext"; do
  [[ -f "$bundle/embedded.mobileprovision" ]] || { echo "::error::Missing embedded profile: $bundle"; exit 1; }
  codesign --verify --strict "$bundle"
  codesign -dvv "$bundle" 2>&1 | grep -Fq "TeamIdentifier=$TEAM_ID" || { echo "::error::Signed bundle Team ID mismatch: $bundle"; exit 1; }
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Info.plist")"
  [[ " $(lipo -archs "$bundle/$exe") " == *' arm64 '* ]] || { echo "::error::arm64 missing in $bundle"; exit 1; }
  profile="$RUNNER_TEMP/$(basename "$bundle").plist"
  security cms -D -i "$bundle/embedded.mobileprovision" > "$profile"
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$profile")" == "$TEAM_ID" ]] || { echo '::error::Profile Team ID mismatch.'; exit 1; }
  expiry="$(/usr/libexec/PlistBuddy -c 'Print :ExpirationDate' "$profile")"
  [[ "$(date -j -f '%Y-%m-%d %H:%M:%S %z' "$expiry" +%s)" -gt "$(date +%s)" ]] || { echo '::error::Profile expired.'; exit 1; }
  /usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.security.application-groups:0' "$profile" | grep -Fxq group.com.viset.visethnote || { echo '::error::Profile omits App Group.'; exit 1; }
  /usr/libexec/PlistBuddy -c 'Print :Entitlements:get-task-allow' "$profile" 2>/dev/null | grep -qi true && { echo '::error::Profile permits get-task-allow.'; exit 1; } || true
  entitlements="$RUNNER_TEMP/$(basename "$bundle").signed-entitlements.plist"
  codesign -d --entitlements :- "$bundle" > "$entitlements" 2>/dev/null
  /usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$entitlements" | grep -Fxq group.com.viset.visethnote || { echo '::error::Signed bundle omits App Group entitlement.'; exit 1; }
  /usr/libexec/PlistBuddy -c 'Print :get-task-allow' "$entitlements" 2>/dev/null | grep -qi true && { echo '::error::Signed bundle allows get-task-allow.'; exit 1; } || true
done
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" == com.viset.visethnote ]] || { echo '::error::App bundle ID mismatch.'; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ext/Info.plist")" == com.viset.visethnote.ShareExtension ]] || { echo '::error::Extension bundle ID mismatch.'; exit 1; }
cp "$ipa" build/ios/ipa/Viseth.ipa
