#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
    printf 'This script requires macOS and Xcode 15 or newer.\n' >&2
    exit 1
fi

profile=${1:-Blocker}
if [[ $# -gt 1 || ! "$profile" =~ ^[A-Za-z][A-Za-z0-9-]{0,31}$ ]]; then
    printf 'Usage: %s [profile], e.g. Alice or Bob\n' "$0" >&2
    exit 1
fi

root=$(cd "$(dirname "$0")/.." && pwd)
package="$root/client/BlockerApp"
bundle_id="local.blocker.$(printf '%s' "$profile" | tr '[:upper:]' '[:lower:]')"
name=Blocker
[[ "$profile" == Blocker ]] || name="Blocker ($profile)"
app="$root/dist/Blocker-$profile.app"

swift build --package-path "$package" --product BlockerApp -c release
bin=$(swift build --package-path "$package" --show-bin-path -c release)
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin/BlockerApp" "$app/Contents/MacOS/BlockerApp"
icon="$root/dist/Blocker.icns"
if [[ ! -s "$icon" || "$root/scripts/render-macos-icon.swift" -nt "$icon" ]]; then
    swift "$root/scripts/render-macos-icon.swift" "$root/dist/Blocker.iconset"
    iconutil -c icns "$root/dist/Blocker.iconset" -o "$icon"
fi
mkdir -p "$app/Contents/Resources"
install -m 644 "$icon" "$app/Contents/Resources/Blocker.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>BlockerApp</string>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleIconFile</key><string>Blocker</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSUserNotificationAlertStyle</key><string>alert</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
