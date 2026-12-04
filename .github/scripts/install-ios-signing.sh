#!/usr/bin/env bash
set -euo pipefail
keychain="$RUNNER_TEMP/viseth-signing.keychain-db"
password="$(openssl rand -hex 24)"
echo "IOS_KEYCHAIN=$keychain" >> "$GITHUB_ENV"
echo "::add-mask::$password"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
printf '%s' "$P12_BASE64" | base64 -D > "$RUNNER_TEMP/signing.p12"
security import "$RUNNER_TEMP/signing.p12" -k "$keychain" -P "$P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain"
security list-keychains -d user -s "$keychain"
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
for label in APP EXT; do
  var="${label}_PROFILE_BASE64"
  profile="$RUNNER_TEMP/$label.mobileprovision"
  printf '%s' "${!var}" | base64 -D > "$profile"
  plist="$RUNNER_TEMP/$label.plist"
  security cms -D -i "$profile" > "$plist"
  expected_id=com.viset.visethnote
  [[ "$label" == EXT ]] && expected_id=com.viset.visethnote.ShareExtension
  actual_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$plist" | sed "s/^[^.]*\.//")"
  [[ "$actual_id" == "$expected_id" ]] || { echo "::error::$label profile bundle ID mismatch."; exit 1; }
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$plist")" == "$TEAM_ID" ]] || { echo "::error::$label profile Team ID mismatch."; exit 1; }
  /usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.security.application-groups:0' "$plist" | grep -Fxq group.com.viset.visethnote || { echo "::error::$label profile omits App Group."; exit 1; }
  /usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices:0' "$plist" >/dev/null 2>&1 || { echo "::error::$label profile is not Ad Hoc or contains no registered devices."; exit 1; }
  name="$(/usr/libexec/PlistBuddy -c 'Print :Name' "$plist")"
  echo "::add-mask::$name"
  echo "IOS_${label}_PROFILE_NAME=$name" >> "$GITHUB_ENV"
  uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$plist")"
  echo "$HOME/Library/MobileDevice/Provisioning Profiles/$uuid.mobileprovision" >> "$RUNNER_TEMP/viseth-installed-profiles.txt"
  cp "$profile" "$HOME/Library/MobileDevice/Provisioning Profiles/$uuid.mobileprovision"
done
echo 'IOS_SIGNING_ENABLED=true' >> "$GITHUB_ENV"
echo 'BUNDLE_ID=com.viset.visethnote' >> "$GITHUB_ENV"
echo 'APP_GROUP=group.com.viset.visethnote' >> "$GITHUB_ENV"
