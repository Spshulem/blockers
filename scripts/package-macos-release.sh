#!/usr/bin/env bash
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || die "Run this on a Mac with Xcode and Developer ID signing."
[[ $# -eq 2 ]] || die "Usage: $0 VERSION BUILD_NUMBER"
version=$1
build_number=$2
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build_number" =~ ^[1-9][0-9]*$ ]] ||
    die "Use a version like 0.2.0 and an increasing numeric build number."
BLOCKER_UPDATE_REPO=${BLOCKER_UPDATE_REPO:-Spshulem/blockers}
[[ "$BLOCKER_UPDATE_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
    die "Set BLOCKER_UPDATE_REPO to the public GitHub repository that serves releases."
[[ "${BLOCKER_DEVELOPER_ID:-}" == "Developer ID Application: "* ]] ||
    die "Set BLOCKER_DEVELOPER_ID to your Developer ID Application signing identity."
[[ -n "${BLOCKER_NOTARY_PROFILE:-}" ]] || die "Set BLOCKER_NOTARY_PROFILE to a notarytool Keychain profile."
security find-identity -v -p codesigning | grep -F "\"$BLOCKER_DEVELOPER_ID\"" >/dev/null ||
    die "The Developer ID Application identity is not available in Keychain."

root=$(cd "$(dirname "$0")/.." && pwd)
sparkle=$("$root/scripts/fetch-sparkle.sh")
account=${BLOCKER_UPDATE_KEY_ACCOUNT:-blocker-release}
public_key=$("$sparkle/bin/generate_keys" --account "$account" -p)
[[ "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "Generate the release key in Keychain first; see docs/distribution.md."

staging=$(mktemp -d "$root/dist/release-$version.XXXXXX")
app="$staging/Blocker.app"
delivery="$staging/release-assets"
mkdir "$delivery"
repo_url="https://github.com/$BLOCKER_UPDATE_REPO"
BLOCKER_SPARKLE_DIR="$sparkle" BLOCKER_APP_OUTPUT="$app" BLOCKER_UPDATE_TEST=0 BLOCKER_BUNDLE_HOST=1 \
    BLOCKER_VERSION="$version" BLOCKER_BUILD_NUMBER="$build_number" \
    BLOCKER_UPDATE_FEED="$repo_url/releases/latest/download/appcast.xml" BLOCKER_UPDATE_PUBLIC_KEY="$public_key" \
    "$root/scripts/build-macos-app.sh"
notary_zip="$staging/notarization.zip"
ditto -c -k --keepParent "$app" "$notary_zip"
xcrun notarytool submit "$notary_zip" --keychain-profile "$BLOCKER_NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict "$app"
spctl --assess --type execute "$app"

zip="$delivery/Blocker-$version.zip"
ditto -c -k --keepParent "$app" "$zip"
if [[ -n "${BLOCKER_RELEASE_NOTES:-}" ]]; then
    install -m 644 "$BLOCKER_RELEASE_NOTES" "$delivery/Blocker-$version.md"
fi
"$sparkle/bin/generate_appcast" --account "$account" --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "$repo_url/releases/download/v$version/" "$delivery"
"$sparkle/bin/sign_update" --verify --account "$account" "$delivery/appcast.xml"
printf 'Prepared %s and %s. Nothing has been uploaded to GitHub.\n' "$zip" "$delivery/appcast.xml"
