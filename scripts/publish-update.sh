#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE_PATH="${1:-}"
MANIFEST_PATH="${2:-}"
HISTORY_PATH="$ROOT_DIR/Resources/app-version-history.json"
HOST="${HANASAND_UPDATE_HOST:-inspur}"
CONTAINER="${HANASAND_UPDATE_CONTAINER:-hanasand_api}"
UPDATE_DIR="/srv/hanasand/app-updates"

if [[ -z "$PACKAGE_PATH" || -z "$MANIFEST_PATH" ]]; then
  cat >&2 <<EOF
Usage: scripts/publish-update.sh <versioned-zip> <manifest.json>

By default this publishes through the SSH alias 'inspur', then copies the
release into the production hanasand_api container's mounted update directory.
Set HANASAND_UPDATE_HOST only when targeting a different configured host.
EOF
  exit 64
fi

PACKAGE_PATH="$(cd "$(dirname "$PACKAGE_PATH")" && pwd)/$(basename "$PACKAGE_PATH")"
MANIFEST_PATH="$(cd "$(dirname "$MANIFEST_PATH")" && pwd)/$(basename "$MANIFEST_PATH")"
[[ -f "$PACKAGE_PATH" ]] || { echo "Package not found: $PACKAGE_PATH" >&2; exit 66; }
[[ -f "$MANIFEST_PATH" ]] || { echo "Manifest not found: $MANIFEST_PATH" >&2; exit 66; }
[[ -f "$HISTORY_PATH" ]] || { echo "Version history not found: $HISTORY_PATH" >&2; exit 66; }

if [[ ! "$HOST" =~ ^[A-Za-z0-9_.-]+$ || ! "$CONTAINER" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "Host and container must be simple SSH/Docker names." >&2
  exit 64
fi

PACKAGE_NAME="$(basename "$PACKAGE_PATH")"
EXPECTED_SHA256="$(shasum -a 256 "$PACKAGE_PATH" | awk '{print $1}')"
EXPECTED_SIZE="$(stat -f%z "$PACKAGE_PATH")"
APP_PATH="$(dirname "$PACKAGE_PATH")/Hanasand.app"

if [[ ! -d "$APP_PATH" ]]; then
  echo "Expected packaged app beside the ZIP: $APP_PATH" >&2
  exit 66
fi
codesign --verify --deep --strict "$APP_PATH"
xcrun stapler validate "$APP_PATH"
spctl --assess --type execute --verbose=4 "$APP_PATH"
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
APP_TEAM="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2; exit}')"

export PACKAGE_NAME EXPECTED_SHA256 EXPECTED_SIZE APP_VERSION APP_TEAM
python3 - "$MANIFEST_PATH" <<'PY'
import json
import os
import re
import sys

manifest_path = sys.argv[1]
manifest = json.loads(open(manifest_path, encoding="utf-8").read())
version = manifest.get("version", "")
if manifest.get("app") != "hanasand-desktop" or manifest.get("platform") != "macos":
    raise SystemExit("Manifest is not for the Hanasand macOS app.")
if manifest.get("channel") != "stable":
    raise SystemExit("Refusing to publish a non-stable app package.")
if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", version):
    raise SystemExit("Stable release version must be numeric semver without a local/prerelease suffix.")
if manifest.get("package") != os.environ["PACKAGE_NAME"]:
    raise SystemExit("Manifest package name does not match the ZIP filename.")
if version != os.environ["APP_VERSION"]:
    raise SystemExit("Manifest version does not match the packaged app bundle.")
if manifest.get("sha256", "").lower() != os.environ["EXPECTED_SHA256"].lower():
    raise SystemExit("Manifest SHA-256 does not match the ZIP.")
if str(manifest.get("size")) != os.environ["EXPECTED_SIZE"]:
    raise SystemExit("Manifest size does not match the ZIP.")
if os.environ["APP_TEAM"] != "8VBNY258K7":
    raise SystemExit("Package is not signed by the paid Hanasand team (8VBNY258K7).")
PY

VERSION="$APP_VERSION"
STAGE="~/.cache/hanasand-app-updates/$VERSION"
ssh "$HOST" "mkdir -p $STAGE"
rsync -az "$PACKAGE_PATH" "$MANIFEST_PATH" "$HISTORY_PATH" "$HOST:$STAGE/"

# The host update directory is root-owned. The production API container has
# the directory bind-mounted read/write; docker cp updates that mounted source
# through the daemon without giving the SSH account broader host permissions.
ssh "$HOST" "docker cp $STAGE/$PACKAGE_NAME $CONTAINER:$UPDATE_DIR/$PACKAGE_NAME && docker cp $STAGE/manifest.json $CONTAINER:$UPDATE_DIR/manifest-$VERSION.json && docker cp $STAGE/app-version-history.json $CONTAINER:$UPDATE_DIR/history-seed.json && docker cp $STAGE/manifest.json $CONTAINER:$UPDATE_DIR/manifest.json"

FEED="$(ssh "$HOST" 'curl -fsS --max-time 15 "https://api.hanasand.com/api/app?platform=macos&version=0.0.0"')"
export FEED VERSION EXPECTED_SHA256
python3 - <<'PY'
import json
import os

feed = json.loads(os.environ["FEED"])
if feed.get("latest_version") != os.environ["VERSION"] or not feed.get("update_available"):
    raise SystemExit(f"Live update feed did not publish {os.environ['VERSION']}: {feed}")
if feed.get("sha256", "").lower() != os.environ["EXPECTED_SHA256"].lower():
    raise SystemExit("Live update feed SHA-256 does not match the published package.")
print(f"Live feed advertises stable Hanasand {feed['latest_version']}.")
PY

HISTORY="$(ssh "$HOST" 'curl -fsS --max-time 15 "https://api.hanasand.com/api/app/history"')"
export HISTORY VERSION
python3 - <<'PY'
import json
import os

releases = json.loads(os.environ["HISTORY"])
versions = {release.get("version") for release in releases}
if os.environ["VERSION"] not in versions:
    raise SystemExit(f"Version history did not publish {os.environ['VERSION']}.")
print(f"Release notes history contains {len(releases)} versions.")
PY

ssh "$HOST" "rm -rf $STAGE"
echo "Published $PACKAGE_NAME to $HOST via $CONTAINER."
