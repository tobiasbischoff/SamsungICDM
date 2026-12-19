#!/bin/sh
# Explicit temporary staging only. Run as the logged-in user, never via sudo.
set -eu
cd "$(dirname "$0")"
[ "$(id -u)" -ne 0 ] || exit 2
make test build/virtual
dir='/Library/Image Capture/Devices'
dest="$dir/SamsungICDM.app"
if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "$dest existiert bereits. Abbruch." >&2
    exit 2
fi
sudo -v
stage=$(sudo mktemp -d "$dir/.icdm.XXXXXX")
backup=$(mktemp -d "$PWD/build/probe.XXXXXX")
cleanup() {
    if [ -e "$dest" ] && [ "$(stat -f %i "$dest")" = "$inode" ]; then
        sudo mv "$dest" "$stage/SamsungICDM.app"
    fi
    sudo mv "$stage" "$backup/staging"
    sudo chown -R "$(id -u):$(id -g)" "$backup/staging"
}
inode=none
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
sudo ditto build/SamsungICDM.app "$stage/SamsungICDM.app"
sudo codesign --verify --strict "$stage/SamsungICDM.app"
inode=$(sudo stat -f %i "$stage/SamsungICDM.app")
sudo mv -n "$stage/SamsungICDM.app" "$dir/"
[ "$(stat -f %i "$dest")" = "$inode" ] || exit 2
case "${1:-}" in
    --gui) build/virtual --gui ;;
    *) sh check-virtual.sh ;;
esac
