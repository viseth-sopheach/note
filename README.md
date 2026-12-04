# Viseth

## Unsigned iOS IPA from GitHub Actions

Open **Actions > Build unsigned iOS IPA > Run workflow**. Leave
`include_share_extension` unchecked for the Scarlet-friendly build. The
Share Extension uses the `group.com.viset.visethnote` App Group, which Scarlet
cannot preserve when it re-signs the app with a personal certificate. Enable
the input only when you specifically need to test the extension.

When the workflow succeeds, open that run and download the
`Viseth-Unsigned` artifact. Unzip it to get `Viseth.ipa`, then import the IPA
into Scarlet and follow Scarlet's prompts to sign and install it on your
iPhone. This build is intentionally unsigned; it is not a direct-install OTA
package.

The workflow uses Flutter 3.50.1 (Dart 3.14.0) and Xcode 27.2 on the pinned
`xcode-27` GitHub-hosted runner. It runs `flutter analyze` and `flutter test`
before creating `build/Viseth.ipa`. Analyzer errors fail the workflow; existing
info-level and warning-level diagnostics are reported without failing it.
The unsigned app is packaged as an IPA with Apple's `ditto` archive options to
preserve the iOS app bundle's packaging metadata for re-signing.
