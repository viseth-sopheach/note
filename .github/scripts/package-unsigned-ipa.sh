#!/usr/bin/env bash
set -euo pipefail

app='build/ios/iphoneos/Runner.app'
ipa='build/Viseth.ipa'
package_dir="$RUNNER_TEMP/viseth-ipa-package"
check_dir="$RUNNER_TEMP/viseth-ipa-check"

if [[ ! -d "$app" ]]; then
  echo '::error::Expected build output build/ios/iphoneos/Runner.app was not found.' >&2
  exit 1
fi

rm -rf "$package_dir" "$check_dir"
mkdir -p "$package_dir/Payload" "$(dirname "$ipa")"
ditto "$app" "$package_dir/Payload/Runner.app"
(
  cd "$package_dir"
  ditto -c -k --sequesterRsrc --keepParent Payload "$GITHUB_WORKSPACE/$ipa"
)

mkdir -p "$check_dir"
ditto -x -k "$ipa" "$check_dir"
app="$check_dir/Payload/Runner.app"
info="$app/Info.plist"
if [[ ! -f "$info" ]]; then
  echo '::error::IPA is missing Payload/Runner.app/Info.plist.' >&2
  exit 1
fi
binary_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$info")"
binary="$app/$binary_name"

project_bundle_id="$(awk -F' = ' '
  /PRODUCT_BUNDLE_IDENTIFIER = / {
    bundle_id = $2
    sub(/;.*/, "", bundle_id)
    if (bundle_id !~ /\.RunnerTests$/) {
      print bundle_id
      exit
    }
  }
' ios/Runner.xcodeproj/project.pbxproj)"
ipa_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")"
if [[ -z "$project_bundle_id" ]]; then
  echo '::error::Could not determine the Runner bundle ID from Runner.xcodeproj/project.pbxproj.' >&2
  exit 1
fi
if [[ "$ipa_bundle_id" != "$project_bundle_id" ]]; then
  echo "::error::IPA bundle ID '$ipa_bundle_id' does not match Runner project bundle ID '$project_bundle_id'." >&2
  exit 1
fi

if [[ ! -f "$binary" ]] || [[ " $(lipo -archs "$binary") " != *' arm64 '* ]]; then
  echo '::error::Runner executable is missing or does not contain arm64.' >&2
  exit 1
fi

for framework in Flutter.framework App.framework; do
  if [[ ! -d "$app/Frameworks/$framework" ]]; then
    echo "::error::IPA is missing $framework." >&2
    exit 1
  fi
done

while IFS= read -r -d '' link; do
  if [[ ! -e "$link" ]]; then
    echo "::error::IPA contains a broken symlink: $link" >&2
    exit 1
  fi
done < <(find "$app" -type l -print0)

echo "IPA validated: $ipa_bundle_id"
