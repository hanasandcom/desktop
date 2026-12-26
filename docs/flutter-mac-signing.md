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

## Automatic Developer ID export

Verified locally with Xcode on an isolated Release archive. The distribution profile can be generated without registering a development Mac. Use an authorized team with an existing Developer ID Application identity. Archive with CODE_SIGNING_ALLOWED=NO on a generic macOS destination. On a temporary copy, ad hoc sign each embedded framework first. Then sign the app ad hoc with hardened runtime and the expanded Runner/Release.entitlements. Expand the Keychain group to the team prefix and bundle identifier and include com.apple.application-identifier and com.apple.developer.team-identifier. This intermediate copy is only input to Xcode export.

Run xcodebuild -exportArchive with -allowProvisioningUpdates and an export options plist specifying method developer-id, destination export, signingStyle automatic and teamID. Exporting the unsigned archive directly produced a valid signature but stripped the app entitlements. Reject that output.

Check codesign --verify --deep --strict, the Developer ID authority, secure timestamp and runtime flag. Compare the signed sandbox, camera, user-selected read/write, network client and Keychain entitlements with the source. Decode Contents/embedded.provisionprofile with security cms and verify the distribution scope, team, application identifier, group and expiry. The successful export was local only. Isolated persistence and notarization remain separate checks.

A separate local-only Flutter entry point was signed using the exported profile, Developer ID and full entitlements. One process stored a unique synthetic ES256 key with FlutterSecureStorage. A second process read it, verified its public fingerprint, produced a device proof for a fixture token without contacting the network, deleted the item and confirmed its absence. This verifies Keychain access for the signed configuration. A real saved session, notarization and the packaged update still require separate checks.
