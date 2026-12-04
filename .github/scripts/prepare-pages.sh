#!/usr/bin/env bash
set -euo pipefail
repo="$(printf '%s' "$REPOSITORY" | tr '[:upper:]' '[:lower:]')"; owner="${repo%%/*}"; name="${repo#*/}"; base="https://${owner}.github.io/${name}"
mkdir -p build/ios/pages
cp build/ios/ipa/Viseth.ipa build/ios/pages/Viseth.ipa
ditto -x -k build/ios/ipa/Viseth.ipa "$RUNNER_TEMP/pages-ipa"
info="$RUNNER_TEMP/pages-ipa/Payload/Runner.app/Info.plist"
bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")"
cat > build/ios/pages/manifest.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>items</key><array><dict><key>assets</key><array><dict><key>kind</key><string>software-package</string><key>url</key><string>${base}/Viseth.ipa</string></dict></array><key>metadata</key><dict><key>bundle-identifier</key><string>${bundle}</string><key>bundle-version</key><string>${version}</string><key>kind</key><string>software</string><key>title</key><string>Viseth</string></dict></dict></array></dict></plist>
PLIST
cat > build/ios/pages/index.html <<HTML
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Viseth</title><body><main><h1>Viseth</h1><a role="button" style="display:inline-block;padding:14px 22px;border-radius:10px;background:#242424;color:#fff;text-decoration:none" href="itms-services://?action=download-manifest&amp;url=${base}/manifest.plist">Install Viseth</a></main></body></html>
HTML
