#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${HANASAND_APP_VERSION:-$(git -C "$ROOT_DIR" rev-parse --short HEAD)}"
CHANNEL="${HANASAND_APP_CHANNEL:-stable}"
if [[ "${HANASAND_ALLOW_ADHOC_SIGNING:-}" == "1" ]]; then
  if [[ -n "${HANASAND_APP_CHANNEL:-}" && "${HANASAND_APP_CHANNEL}" != "local" ]]; then
    echo "Ad-hoc packages are local-only; do not assign them a release channel." >&2
    exit 64
  fi
  CHANNEL="local"
fi
RELEASED_AT="${HANASAND_APP_RELEASED_AT:-$(date -u +"%Y-%m-%dT%H:%M:%SZ")}"
RELEASE_NOTES="${HANASAND_APP_RELEASE_NOTES:-Desktop app update from commit $(git -C "$ROOT_DIR" rev-parse --short HEAD).}"
DIST_DIR="${HANASAND_APP_OUTPUT_DIR:-${ROOT_DIR}/dist}"
if [[ "${DIST_DIR}" != /* ]]; then
  DIST_DIR="${PWD}/${DIST_DIR}"
fi
BUILD_CONFIGURATION="${HANASAND_BUILD_CONFIGURATION:-release}"
if [[ "$BUILD_CONFIGURATION" != "debug" && "$BUILD_CONFIGURATION" != "release" ]]; then
  echo "Invalid HANASAND_BUILD_CONFIGURATION: ${BUILD_CONFIGURATION} (expected debug or release)." >&2
  exit 64
fi
BUILD_DIR="${ROOT_DIR}/.build/${BUILD_CONFIGURATION}"
APP_DIR="${DIST_DIR}/Hanasand.app"
PACKAGE_PATH="${DIST_DIR}/Hanasand-${VERSION}-macos.zip"
ICON_FILE="${ROOT_DIR}/Resources/Hanasand.icns"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][A-Za-z0-9.]+)?$ ]]; then
  cat >&2 <<EOF
Invalid HANASAND_APP_VERSION: ${VERSION}
Desktop updater versions must be semantic, e.g. 0.1.29.
Branch names such as local-ai-simplified must not be written into CFBundleShortVersionString.
EOF
  exit 64
fi

rm -rf "$APP_DIR" "$PACKAGE_PATH"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$DIST_DIR"

swift build --package-path "$ROOT_DIR" -c "$BUILD_CONFIGURATION"
BUILD_DIR="$(swift build --package-path "$ROOT_DIR" -c "$BUILD_CONFIGURATION" --show-bin-path)"

cp "$BUILD_DIR/Hanasand" "$APP_DIR/Contents/MacOS/Hanasand"
chmod +x "$APP_DIR/Contents/MacOS/Hanasand"
cp -R "$BUILD_DIR/Hanasand_Hanasand.bundle" "$APP_DIR/Contents/Resources/"
# SwiftUI resolves literal control labels against the application bundle.
catalog_root="$BUILD_DIR/Hanasand_Hanasand.bundle"
if [[ -d "$catalog_root/Contents/Resources" ]]; then
  catalog_root="$catalog_root/Contents/Resources"
fi
for language in en nb es; do
  cp -R "$catalog_root/$language.lproj" "$APP_DIR/Contents/Resources/"
done
if [[ -f "$ICON_FILE" ]]; then
  cp "$ICON_FILE" "$APP_DIR/Contents/Resources/Hanasand.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Hanasand</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleIdentifier</key>
  <string>com.hanasand.desktop</string>
  <key>CFBundleName</key>
  <string>Hanasand</string>
  <key>CFBundleDisplayName</key>
  <string>Hanasand</string>
  <key>CFBundleIconFile</key>
  <string>Hanasand</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleSignature</key>
  <string>????</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSCameraUsageDescription</key>
  <string>Hanasand uses the camera to capture pages for document scans.</string>
  <key>NSPhotoLibraryUsageDescription</key>
  <string>Hanasand reads your Photos library so you can review photos and delete marked images.</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>MacOSX</string>
  </array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>com.hanasand.desktop.sso</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>hanasand-desktop</string>
        <string>hanasand</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Keep the legacy package-type marker alongside Info.plist. Launch Services
# uses this in addition to the executable metadata when registering app bundles.
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

if [[ "${HANASAND_ALLOW_ADHOC_SIGNING:-}" == "1" ]]; then
  echo "Signing ad-hoc because HANASAND_ALLOW_ADHOC_SIGNING=1 is set." >&2
  codesign --force --deep --sign - "$APP_DIR"
else
  SIGN_IDENTITY="${HANASAND_CODESIGN_IDENTITY:-}"
  if [[ -z "$SIGN_IDENTITY" ]] && command -v security >/dev/null 2>&1; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Developer ID Application:/ { print $2; exit }')"
  fi

  if [[ -n "$SIGN_IDENTITY" ]]; then
    if [[ "$CHANNEL" == "stable" && "$SIGN_IDENTITY" != Developer\ ID\ Application:* && ! "$SIGN_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ ]]; then
      echo "Stable macOS releases must use a Developer ID Application identity name or SHA-1 fingerprint." >&2
      exit 65
    fi
    SIGNING_KEYCHAIN_ARGS=()
    if [[ -n "${HANASAND_CODESIGN_KEYCHAIN:-}" ]]; then
      if [[ -n "${HANASAND_CODESIGN_KEYCHAIN_PASSWORD_SERVICE:-}" ]]; then
        KEYCHAIN_ACCOUNT="$(id -un)"
        KEYCHAIN_PASSWORD="$(security find-generic-password -a "$KEYCHAIN_ACCOUNT" -s "$HANASAND_CODESIGN_KEYCHAIN_PASSWORD_SERVICE" -w "$HOME/Library/Keychains/login.keychain-db")"
        security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$HANASAND_CODESIGN_KEYCHAIN"
        unset KEYCHAIN_PASSWORD
      fi
      SIGNING_KEYCHAIN_ARGS=(--keychain "$HANASAND_CODESIGN_KEYCHAIN")
    fi
    if [[ ${#SIGNING_KEYCHAIN_ARGS[@]} -gt 0 ]]; then
      codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "${SIGNING_KEYCHAIN_ARGS[@]}" "$APP_DIR"
    else
      codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$APP_DIR"
    fi
    SIGNATURE_DETAILS="$(codesign -dv --verbose=4 "$APP_DIR" 2>&1 || true)"
    SIGNER_TEAM_ID="$(printf '%s\n' "$SIGNATURE_DETAILS" | awk -F '[()]' '/^Authority=/ { if ($2 ~ /^[A-Z0-9]+$/) { print $2; exit } }')"
    BUNDLE_TEAM_ID="$(printf '%s\n' "$SIGNATURE_DETAILS" | awk -F= '/^TeamIdentifier=/ { print $2; exit }')"
    if [[ -n "$SIGNER_TEAM_ID" && -n "$BUNDLE_TEAM_ID" && "$SIGNER_TEAM_ID" != "$BUNDLE_TEAM_ID" ]]; then
      echo "Signing certificate team $SIGNER_TEAM_ID does not match the signed app team $BUNDLE_TEAM_ID." >&2
      echo "Refusing to package an update with a mismatched Apple signing identity." >&2
      exit 65
    fi
    if [[ "$CHANNEL" == "stable" ]]; then
      if ! printf '%s\n' "$SIGNATURE_DETAILS" | grep -Fqx 'Authority=Developer ID Application: Eirik Hanasand (8VBNY258K7)' || [[ "$BUNDLE_TEAM_ID" != "8VBNY258K7" ]]; then
        echo "Stable macOS releases must be signed by the Hanasand Developer ID Application identity." >&2
        exit 65
      fi
    fi
  else
  cat >&2 <<EOF
No valid Apple Development signing identity found.
Refusing to package an ad-hoc desktop update because macOS privacy permissions
such as Screen Recording are tied to the app signature and will be lost.

Set HANASAND_CODESIGN_IDENTITY to a valid identity, or set
HANASAND_ALLOW_ADHOC_SIGNING=1 only for throwaway local builds.
EOF
    exit 65
  fi
fi

codesign --verify --deep --strict --verbose=2 "$APP_DIR"

if [[ "$CHANNEL" == "stable" ]]; then
  NOTARY_PROFILE="${HANASAND_NOTARY_PROFILE:-hanasand-notary}"
  if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "Notarization credentials are missing. Store a notarytool profile named '$NOTARY_PROFILE' in Keychain, then retry." >&2
    exit 65
  fi

  NOTARY_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hanasand-notary.XXXXXX")"
  NOTARY_ZIP="$NOTARY_DIR/Hanasand-notary.zip"
  trap 'rm -rf "$NOTARY_DIR"' EXIT
  ditto -c -k --keepParent "$APP_DIR" "$NOTARY_ZIP"
  xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_DIR"
  xcrun stapler validate "$APP_DIR"
  spctl --assess --type execute --verbose=4 "$APP_DIR"
fi

(
  cd "$DIST_DIR"
  ditto -c -k --keepParent "Hanasand.app" "$(basename "$PACKAGE_PATH")"
)

SHA256="$(shasum -a 256 "$PACKAGE_PATH" | awk '{print $1}')"
SIZE="$(stat -f%z "$PACKAGE_PATH")"

VERSION="${VERSION}" \
PACKAGE_NAME="$(basename "$PACKAGE_PATH")" \
SHA256="${SHA256}" \
SIZE="${SIZE}" \
DIST_DIR="${DIST_DIR}" \
CHANNEL="${CHANNEL}" \
RELEASED_AT="${RELEASED_AT}" \
RELEASE_NOTES="${RELEASE_NOTES}" \
python3 - <<'PY'
import json
import os
from pathlib import Path

manifest = {
    "app": "hanasand-desktop",
    "platform": "macos",
    "version": os.environ["VERSION"],
    "package": os.environ["PACKAGE_NAME"],
    "sha256": os.environ["SHA256"],
    "size": int(os.environ["SIZE"]),
    "channel": os.environ["CHANNEL"],
    "released_at": os.environ["RELEASED_AT"],
    "notes": os.environ["RELEASE_NOTES"],
}

Path(os.environ.get("DIST_DIR", "dist")).joinpath("manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

printf '%s\n' "$PACKAGE_PATH"
