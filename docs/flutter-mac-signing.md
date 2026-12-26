# Flutter macOS signing

The Flutter Runner uses its own bundle identifier, `com.hanasand.hanasandDesktop`. Keep the existing Swift app and its update channel separate.

Use the Apple Developer team's Developer ID Application certificate and a matching macOS Developer ID provisioning profile for the explicit Flutter identifier. The profile must grant the app's Keychain group. In Certificates, Identifiers & Profiles, check for an existing matching profile first. If missing, register the explicit macOS App ID if necessary, then create a Developer ID distribution profile for it using the existing certificate. Download and install the profile in Xcode. Keep the private key on the signing Mac.

The Release configuration accepts `HANASAND_MAC_PROFILE` on Runner only. Set it to the installed profile name. Passing a global provisioning profile specifier also forces unrelated Swift package targets to use that profile and breaks the build.

Run from `flutter_desktop/macos` after Flutter dependency resolution, with `DEVELOPMENT_TEAM` set to the matching team.

```sh
xcodebuild -workspace Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Developer ID Application' \
  DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:?}" \
  HANASAND_MAC_PROFILE="${HANASAND_MAC_PROFILE:?}" build
```

Verify the signed bundle and embedded profile before testing Keychain persistence across restarts in an isolated account. An unsigned compile does not verify Keychain access. Distribution also requires notarization and the remaining release checks.
