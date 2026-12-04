# Viseth

## iOS IPA from GitHub Actions

The `Build iOS IPA` workflow builds and exports a signed Ad Hoc IPA containing
both the app and its Share Extension. It preserves the existing bundle IDs
(`com.viset.visethnote` and `com.viset.visethnote.ShareExtension`), App Group
(`group.com.viset.visethnote`), and entitlements. The workflow fails if any
signing credential is missing or invalid; it never uploads an unsigned IPA.

Ad Hoc signing embeds the provisioning profile in each app target. The iPhone
can install directly from the Pages link in Safari without Scarlet and without
importing a certificate or provisioning profile on the device. Apple Ad Hoc
profiles still authorize only registered device UDIDs. Register each target
iPhone in the Apple Developer account and include it in both profiles before
building.

Configure these exact names under the repository's **Settings > Secrets and
variables > Actions > New repository secret**:

| Secret | Value |
| --- | --- |
| `P12_BASE64` | Base64 of the Apple Distribution `.p12` containing its private key |
| `P12_PASSWORD` | Password used to export that `.p12` |
| `APP_PROFILE_BASE64` | Base64 of an Ad Hoc profile for `com.viset.visethnote` |
| `EXT_PROFILE_BASE64` | Base64 of an Ad Hoc profile for `com.viset.visethnote.ShareExtension` |
| `TEAM_ID` | The 10-character Apple Developer Team ID for the certificate and profiles |

Both profiles must be issued by that team, include the existing App Group, and
include the intended devices. Keep the `.p12`, private key, export password,
profiles, and Base64 values out of the repository. Create the `.p12` from the
Apple Distribution certificate and its private key in Keychain Access. Encode
it and each downloaded `.mobileprovision` file without altering the bytes:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("distribution.p12")) | Set-Clipboard
```

On macOS or Linux, use `base64 < distribution.p12 | tr -d '\n'` and the same
command for each profile. Paste each encoded result into its corresponding
GitHub Secret. The workflow validates the profile bundle IDs, team, App Group,
Ad Hoc device list, and signature for both targets, then uploads the
`Viseth-Scarlet-AdHoc` artifact only after the IPA passes those checks. Its
Actions summary reports the package and embedded signing metadata verification.

## iOS over-the-air install with GitHub Pages

Enable Pages at **Settings > Pages > Build and deployment > Source: GitHub
Actions**. The iOS workflow validates the signed IPA, then publishes
`Viseth.ipa`, `manifest.plist`, and an install page at
`https://<owner>.github.io/<repo>/`. Keep that page URL unlisted. Pages for a
private repository requires a paid GitHub plan; otherwise make the repository
public or host the install page and IPA elsewhere over HTTPS.

The Ad Hoc profiles must both contain the iPhone's registered UDID: add the
device in the Apple Developer account, regenerate/download both the app and
Share Extension profiles with that device selected, then update `APP_PROFILE_BASE64`
and `EXT_PROFILE_BASE64`. The device needs no certificate or profile import;
the IPA embeds its signed provisioning profiles. Ad Hoc installation still
requires registered device UDIDs.

From **Actions > Build iOS Ad Hoc IPA > Run workflow**, start the build and
deploy. On success, open the run and download the `Viseth-Scarlet-AdHoc`
artifact as a fallback, or open the install page URL printed in the run
summary on the registered iPhone. The workflow uses Flutter 3.47.0 stable on
`macos-15` with Xcode 16.4 and runs `flutter analyze` and `flutter test` before
signing. A second workflow, **Build Android Release**, runs manually and
requires `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`; it refuses to produce an
unsigned/debug-signed release.
