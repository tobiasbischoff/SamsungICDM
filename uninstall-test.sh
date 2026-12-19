#!/bin/sh
# Remove only the test package recorded by Installer.
set -eu
identifier=local.samsungicdm.test
app='/Library/Image Capture/Devices/SamsungICDM.app'
if ! pkgutil --pkg-info "$identifier" >/dev/null 2>&1; then
    echo "Kein installiertes Testpaket gefunden."
    exit 0
fi
[ -d "$app" ] && [ ! -L "$app" ] || exit 1
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$identifier" ] || exit 1
pkgutil --file-info "$app/Contents/MacOS/SamsungICDM" | grep -Fq "pkgid: $identifier" || exit 1
if pgrep -x SamsungICDM >/dev/null; then
    echo "Zuerst alle Scanprogramme schließen." >&2
    exit 1
fi
if [ "${1:-}" != --remove ]; then
    echo "Mit --remove das Testpaket entfernen."
    exit 0
fi
sudo -v
sudo rm -R "$app"
sudo pkgutil --forget "$identifier"
