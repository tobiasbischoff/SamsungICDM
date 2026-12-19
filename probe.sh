#!/bin/sh
set -eu
cd "$(dirname "$0")"
make build/discover build/probe
records=$(build/discover)
endpoint=$(printf '%s\n' "$records" | sed -n 's/^Samsung M2070 Series: //p' | sort -u)
[ "$(printf '%s\n' "$endpoint" | wc -l)" -eq 1 ] || exit 2
exec build/probe "${endpoint%:*}" "${endpoint##*:}" "${1:-info}"
