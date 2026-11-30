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
build=(--package-path "$package" --product BlockerApp -c release)
bin_args=(--package-path "$package" -c release)
sparkle=${BLOCKER_SPARKLE_DIR:-}
sign=(-)

if [[ -n "$sparkle" ]]; then
    [[ -d "$sparkle/Sparkle.framework" ]]
    feed=${BLOCKER_UPDATE_FEED:?Set the Sparkle appcast URL}
    public_key=${BLOCKER_UPDATE_PUBLIC_KEY:?Set the Sparkle public key}
    version=${BLOCKER_VERSION:?Set the release version}
    build_number=${BLOCKER_BUILD_NUMBER:?Set the numeric build version}
    [[ "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ &&
       "$build_number" =~ ^[1-9][0-9]*$ ]] || { printf 'Invalid update key or version.\n' >&2; exit 1; }
    app=${BLOCKER_APP_OUTPUT:?Choose a staged app destination for updates}
    scratch="$(dirname "$app")/swift-build"
    bin_args+=(--scratch-path "$scratch")
    build+=(--scratch-path "$scratch" -Xswiftc -F -Xswiftc "$sparkle"
        -Xlinker -F -Xlinker "$sparkle" -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
    if [[ "${BLOCKER_UPDATE_TEST:-0}" == 1 ]]; then
        [[ "$feed" =~ ^http://127\.0\.0\.1:[1-9][0-9]*/ ]] ||
            { printf 'Update test builds require a loopback feed.\n' >&2; exit 1; }
    else
        [[ "$profile" == Blocker && "$feed" =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/releases/latest/download/appcast\.xml$ &&
           "${BLOCKER_DEVELOPER_ID:-}" == "Developer ID Application: "* ]] ||
            { printf 'Distribution builds require the release profile, a GitHub HTTPS feed, and Developer ID Application signing.\n' >&2; exit 1; }
        sign=("$BLOCKER_DEVELOPER_ID" --options runtime --timestamp)
    fi
    bin_args+=(--arch arm64 --arch x86_64)
    build+=(--arch arm64 --arch x86_64)
fi

swift build "${build[@]}"
bin=$(swift build "${bin_args[@]}" --show-bin-path)
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin/BlockerApp" "$app/Contents/MacOS/BlockerApp"
icon="$root/dist/Blocker.icns"
glyph="$package/Sources/BlockerApp/BlockerGlyph.swift"
if [[ ! -s "$icon" || "$root/scripts/render-macos-icon.swift" -nt "$icon" || "$glyph" -nt "$icon" ]]; then
    mkdir -p "$root/dist"
    swiftc -parse-as-library "$root/scripts/render-macos-icon.swift" "$glyph" -o "$root/dist/render-blocker-icon"
    "$root/dist/render-blocker-icon" "$root/dist/Blocker.iconset"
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
    <key>NSLocalNetworkUsageDescription</key><string>Blocker connects to the Mac hosting your workspace when you join on the same network.</string>
    <key>NSUserNotificationAlertStyle</key><string>alert</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
PLIST

plist="$app/Contents/Info.plist"
source_revision=$(git -C "$root" rev-parse --verify HEAD 2>/dev/null || true)
if [[ -e "$root/.git" && "$source_revision" =~ ^[0-9a-f]{40}$ ]] &&
   [[ -z "$(git -C "$root" status --porcelain --untracked-files=normal -- backend client scripts)" ]]; then
    plutil -insert BlockerSourceRevision -string "$source_revision" "$plist"
fi

if [[ -n "$sparkle" ]]; then
    architectures=" $(xcrun lipo -archs "$app/Contents/MacOS/BlockerApp") "
    [[ "$architectures" == *" arm64 "* && "$architectures" == *" x86_64 "* ]] ||
        { printf 'The updater build must contain arm64 and x86_64.\n' >&2; exit 1; }
    plutil -replace CFBundleShortVersionString -string "$version" "$plist"
    plutil -replace CFBundleVersion -string "$build_number" "$plist"
    plutil -insert SUFeedURL -string "$feed" "$plist"
    plutil -insert SUPublicEDKey -string "$public_key" "$plist"
    plutil -insert SUEnableAutomaticChecks -bool YES "$plist"
    plutil -insert SUAutomaticallyUpdate -bool YES "$plist"
    plutil -insert SURequireSignedFeed -bool YES "$plist"
    plutil -insert SUSignedFeedFailureExpirationInterval -integer 0 "$plist"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$plist"

    framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$(dirname "$framework")"
    ditto "$sparkle/Sparkle.framework" "$framework"
    install -m 644 "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
    nested="$framework/Versions/B"
    for component in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
        if [[ -e "$nested/$component" ]]; then
            codesign --force --sign "${sign[@]}" --preserve-metadata=entitlements "$nested/$component"
        fi
    done
    codesign --force --sign "${sign[@]}" "$framework"
fi
if [[ "${BLOCKER_BUNDLE_HOST:-0}" == 1 ]]; then
    host_runtime=$("$root/scripts/fetch-node.sh")
    mkdir -p "$app/Contents/Helpers" "$app/Contents/Resources/BlockerHost"
    install -m 755 "$host_runtime/blocker-node" "$app/Contents/Helpers/blocker-node"
    install -m 644 "$root/backend/"{server,report,lan}.mjs "$app/Contents/Resources/BlockerHost/"
    install -m 644 "$host_runtime/Node-LICENSE.txt" "$app/Contents/Resources/"
    codesign --force --sign "${sign[@]}" "$app/Contents/Helpers/blocker-node"
    "$app/Contents/Helpers/blocker-node" --jitless --version
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"
