# Viseth

## iOS IPA from GitHub Actions

The `Build iOS IPA` workflow builds and exports a signed Ad Hoc IPA containing
both the app and its Share Extension. It preserves the existing bundle IDs
(`com.viset.visethnote` and `com.viset.visethnote.ShareExtension`), App Group
(`group.com.viset.visethnote`), and entitlements. The workflow fails if any
signing credential is missing or invalid; it never uploads an unsigned IPA.

Ad Hoc signing embeds the provisioning profile in each app target, so Scarlet
can install the IPA without importing a certificate or provisioning profile at
installation time. Apple Ad Hoc profiles still authorize only registered device
UDIDs. Register each target iPhone in the Apple Developer account and include
it in both profiles before building. This does not use an enterprise profile or
bypass Apple's signing and device-registration requirements.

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

From Windows, run the workflow at
<https://github.com/viset-sopheach/note/actions> and download the
`Viseth-Scarlet-AdHoc` artifact from a successful run.
