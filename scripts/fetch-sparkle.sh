#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
version=2.10.1
checksum=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
cache="$root/dist/vendor"
archive="$cache/Sparkle-$version.tar.xz"
mkdir -p "$cache"

if [[ ! -f "$archive" ]]; then
    download=$(mktemp "$cache/download.XXXXXX")
    trap 'rm -f "$download"' EXIT
    curl --fail --silent --show-error --location --retry 2 --proto '=https' \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" \
        --output "$download"
    actual=$(shasum -a 256 "$download" | awk '{ print $1 }')
    [[ "$actual" == "$checksum" ]] || { printf 'Sparkle archive checksum mismatch.\n' >&2; exit 1; }
    mv "$download" "$archive"
fi

actual=$(shasum -a 256 "$archive" | awk '{ print $1 }')
[[ "$actual" == "$checksum" ]] || { printf 'Sparkle archive checksum mismatch: %s\n' "$archive" >&2; exit 1; }
destination=$(mktemp -d "$cache/sparkle-$version.XXXXXX")
tar -xf "$archive" -C "$destination" ./Sparkle.framework ./bin/generate_keys ./bin/generate_appcast ./bin/sign_update ./LICENSE
printf '%s\n' "$destination"
