#!/bin/sh
# Use an already staged test bundle only.
set -eu
cd "$(dirname "$0")"
app='/Library/Image Capture/Devices/SamsungICDM.app'
codesign --verify --strict "$app"
diff -qr build/SamsungICDM.app "$app"
for mode in --scan --overview --gray --file --adf --cancel --crop --scan; do
    echo "$mode"
    build/virtual "$mode"
    # Bound this check to the test duration. The driver has no idle timer.
    attempts=0
    while pgrep -x SamsungICDM >/dev/null; do
        if [ "$attempts" -ge 150 ]; then
            echo "SamsungICDM läuft nach 15 Sekunden noch." >&2
            exit 1
        fi
        sleep 0.1
        attempts=$((attempts+1))
    done
    echo "Prozess beendet, zusätzliche Warteintervalle à 100 ms: $attempts"
done
