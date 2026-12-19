#!/bin/sh
# Build and verify only. Never run Installer here.
set -eu
cd "$(dirname "$0")"
app=SamsungICDM.app
identifier=local.samsungicdm.test
out=build/SamsungICDM-Test.pkg
if [ "${1:-}" = --driver ]; then
    app=M2070Network.app
    identifier=local.samsungicdm.m2070
    out=build/M2070Network.pkg
fi
src=build/$app
[ "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = "$identifier" ]
version=$(plutil -extract CFBundleVersion raw "$src/Contents/Info.plist")
stage=$(mktemp -d build/package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root"
ditto --noextattr --norsrc "$src" "$stage/root/$app"
codesign --verify --strict "$stage/root/$app"
pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
plutil -replace 0.BundleOverwriteAction -string upgrade "$stage/components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" \
    --identifier "$identifier" --version "$version" --ownership recommended \
    --install-location '/Library/Image Capture/Devices' "$stage/test.pkg"
pkgutil --expand-full "$stage/test.pkg" "$stage/expanded"
payload="$stage/expanded/Payload"
[ "$(ls -A "$payload")" = "$app" ]
codesign --verify --strict "$payload/$app"
diff -qr "$src" "$payload/$app"
mv "$stage/test.pkg" "$out"
printf 'Paket geprüft: %s\n' "$out"
