#!/bin/sh
# Remove only the driver package recorded by Installer.
set -eu
identifier=local.samsungicdm.m2070
app='/Library/Image Capture/Devices/M2070Network.app'
if ! pkgutil --pkg-info "$identifier" >/dev/null 2>&1; then
    echo "No driver package receipt found."
    exit 0
fi
[ -d "$app" ] && [ ! -L "$app" ] || exit 1
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$identifier" ] || exit 1
# On some macOS versions --file-info omits the package ID even when
# the Installer receipt correctly lists the executable.
receipt=$(pkgutil --pkg-info-plist "$identifier")
location=$(printf '%s' "$receipt" | plutil -extract install-location raw -)
[ "/${location#/}" = "/Library/Image Capture/Devices" ] || exit 1
[ "$(printf '%s' "$receipt" | plutil -extract volume raw -)" = / ] || exit 1
pkgutil --files "$identifier" | grep -Fxq 'M2070Network.app/Contents/MacOS/M2070Network' || exit 1
if pgrep -x M2070Network >/dev/null; then
    echo "Close all scanning apps first." >&2
    exit 1
fi
if [ "${1:-}" != --remove ]; then
    echo "Verified M2070Network.app and its receipt. Run with --remove to uninstall."
    exit 0
fi
sudo -v
sudo rm -R "$app"
sudo pkgutil --forget "$identifier"
