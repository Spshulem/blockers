#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -s)" == Darwin ]]
root=$(cd "$(dirname "$0")/.." && pwd)
version=24.22.3
cache="$root/dist/vendor"
mkdir -p "$cache"
stage=$(mktemp -d "$cache/node-$version.XXXXXX")
for architecture in arm64 x64; do
    case "$architecture" in
        arm64) checksum=ff6e17d4874b76d272212b908cc020d6e815fba5a6c7eaaa06add725840307fd ;;
        x64) checksum=977614af0504c81045e7fd85596dbca0e5f951b96681516dadafedcca8c447f7 ;;
    esac
    name="node-v$version-darwin-$architecture"
    archive="$cache/$name.tar.gz"
    if [[ ! -f "$archive" ]]; then
        download="$stage/$name.tar.gz"
        curl --fail --silent --show-error --location --retry 2 --proto '=https' \
            "https://nodejs.org/dist/v$version/$name.tar.gz" --output "$download"
        printf '%s  %s\n' "$checksum" "$download" | shasum -a 256 --check --status
        mv "$download" "$archive"
    fi
    printf '%s  %s\n' "$checksum" "$archive" | shasum -a 256 --check --status
    tar -xzf "$archive" -C "$stage" "$name/bin/node" "$name/LICENSE"
done
xcrun lipo -create "$stage/node-v$version-darwin-arm64/bin/node" "$stage/node-v$version-darwin-x64/bin/node" \
    -output "$stage/blocker-node"
cp "$stage/node-v$version-darwin-arm64/LICENSE" "$stage/Node-LICENSE.txt"
printf '%s\n' "$stage"
