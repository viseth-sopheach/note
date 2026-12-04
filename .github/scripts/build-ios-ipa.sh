#!/usr/bin/env bash
set -euo pipefail
export BUNDLE_ID=com.viset.visethnote APP_GROUP=group.com.viset.visethnote IOS_SIGNING_ENABLED=true TEAM_ID
export IOS_EXTENSION_PROFILE_NAME="$IOS_EXT_PROFILE_NAME"
if ! xcodebuild -list -project ios/Runner.xcodeproj | grep -q ShareExtension; then
  ruby ios/add_share_extension.rb
fi
mkdir -p build/ios
cat > "$RUNNER_TEMP/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>method</key><string>release-testing</string><key>signingStyle</key><string>manual</string><key>teamID</key><string>${TEAM_ID}</string><key>provisioningProfiles</key><dict><key>com.viset.visethnote</key><string>${IOS_APP_PROFILE_NAME}</string><key>com.viset.visethnote.ShareExtension</key><string>${IOS_EXT_PROFILE_NAME}</string></dict></dict></plist>
PLIST
set -o pipefail
flutter build ipa --release --build-number "$GITHUB_RUN_NUMBER" --export-options-plist "$RUNNER_TEMP/ExportOptions.plist" 2>&1 | tee build/ios/flutter-build.log
