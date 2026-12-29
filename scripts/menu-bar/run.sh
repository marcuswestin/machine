#!/bin/sh
set -eu
src="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/menu-wallpaper.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
/usr/bin/swiftc -module-cache-path "$scratch/modules" "$src/adjust.swift" -o "$scratch/adjust"
"$scratch/adjust" "$src" "$scratch" "$@"
