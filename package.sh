#!/bin/sh
# Build the isolated virtual test package. Never run Installer here.
set -eu
cd "$(dirname "$0")"
app=SamsungICDM.app
src=build/$app
identifier=local.samsungicdm.test
[ "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = "$identifier" ]
version=$(plutil -extract CFBundleVersion raw "$src/Contents/Info.plist")
stage=$(mktemp -d build/package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
out=build/SamsungICDM-Test.pkg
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
printf 'Virtuelles Testpaket geprüft: %s\n' "$out"
