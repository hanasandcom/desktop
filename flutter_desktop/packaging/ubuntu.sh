#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(dpkg --print-architecture)" == amd64 ]]
version=$(sed -nE 's/^version: ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' pubspec.yaml)
[[ -n "$version" ]]
bundle=build/linux/x64/release/bundle
[[ -x "$bundle/hanasand_desktop" ]]
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/DEBIAN" "$root/opt/hanasand" "$root/usr/bin" "$root/usr/share/applications"
cp -a "$bundle/." "$root/opt/hanasand/"
install -Dm644 packaging/hanasand.png "$root/usr/share/icons/hicolor/256x256/apps/hanasand.png"
ln -s /opt/hanasand/hanasand_desktop "$root/usr/bin/hanasand"
cat > "$root/DEBIAN/control" <<CONTROL
Package: hanasand-desktop
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Maintainer: Hanasand <support@hanasand.com>
Depends: libglib2.0-bin, libgtk-3-0t64, libsecret-1-0, libjsoncpp25, libstdc++6, libgl1, libsqlite3-0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good
Recommends: gnome-keyring, gstreamer1.0-libav
Description: Hanasand desktop workspace
CONTROL
cat > "$root/usr/share/applications/com.hanasand.hanasand_desktop.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hanasand
Icon=hanasand
Exec=/opt/hanasand/hanasand_desktop %u
Terminal=false
Categories=Office;
MimeType=x-scheme-handler/hanasand;x-scheme-handler/hanasand-desktop;
DESKTOP
chmod 755 "$root"
out=build/hanasand-desktop_amd64.deb
dpkg-deb --root-owner-group --build "$root" "$out"
dpkg-deb --info "$out"
sha256sum "$out"
