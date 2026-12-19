#!/bin/sh
# Remove only the driver package recorded by Installer.
set -eu
identifier=local.samsungicdm.m2070
app='/Library/Image Capture/Devices/M2070Network.app'
if ! pkgutil --pkg-info "$identifier" >/dev/null 2>&1; then
    echo "Kein installiertes Treiberpaket gefunden."
    exit 0
fi
[ -d "$app" ] && [ ! -L "$app" ] || exit 1
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$identifier" ] || exit 1
pkgutil --file-info "$app/Contents/MacOS/M2070Network" | grep -Fq "pkgid: $identifier" || exit 1
if pgrep -x M2070Network >/dev/null; then
    echo "Zuerst alle Scanprogramme schließen." >&2
    exit 1
fi
if [ "${1:-}" != --remove ]; then
    echo "Mit --remove das Treiberpaket entfernen."
    exit 0
fi
sudo -v
sudo rm -R "$app"
sudo pkgutil --forget "$identifier"
