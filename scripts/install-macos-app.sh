#!/usr/bin/env bash
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || die "Blocker installs on macOS."

root=$(cd "$(dirname "$0")/.." && pwd)
node=${BLOCKER_NODE:-$(command -v node || true)}
[[ "$node" = /* && -x "$node" ]] && "$node" -e 'process.exit(Number(process.versions.node.split(".")[0]) < 22 ? 1 : 0)' ||
    die "Node.js 22 or later is required. Set BLOCKER_NODE to its absolute executable path if it isn’t on PATH."

apps="$HOME/Applications"
app="$apps/Blocker.app"
state="$HOME/Library/Application Support/Blocker"
agents="$HOME/Library/LaunchAgents"
label=local.blocker.backend
plist="$agents/$label.plist"
domain="gui/$(id -u)"
service="$domain/$label"
launchctl print "$domain" >/dev/null 2>&1 || die "Sign in to the Mac desktop before installing."

app_is_running() {
    ps -axo command= | awk -v path="$app/Contents/MacOS/BlockerApp" '$0 == path { found = 1 } END { exit !found }'
}

if [[ -e "$app" || -L "$app" ]]; then
    [[ ! -L "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null)" == local.blocker.blocker ]] ||
        die "$app already exists and is not the local Blocker bundle."
fi
if [[ -e "$plist" || -L "$plist" ]]; then
    [[ ! -L "$plist" ]] && [[ "$(plutil -extract ProgramArguments.1 raw "$plist" 2>/dev/null)" == "$state/server.mjs" ]] ||
        die "$plist already exists and is not managed by this installer."
fi

active=false
if launchctl print "$service" >/dev/null 2>&1; then
    [[ -f "$plist" ]] || die "A different LaunchAgent is already using $label."
    active=true
elif /usr/sbin/lsof -nP -iTCP:4317 -sTCP:LISTEN >/dev/null 2>&1; then
    die "Port 4317 is busy. Stop the process using it before installing Blocker."
fi

"$root/scripts/build-macos-app.sh"
release="$root/dist/Blocker-Blocker.app"
same_app=false
if cmp -s "$release/Contents/Info.plist" "$app/Contents/Info.plist" &&
   cmp -s "$release/Contents/_CodeSignature/CodeResources" "$app/Contents/_CodeSignature/CodeResources" &&
   cmp -s "$release/Contents/MacOS/BlockerApp" "$app/Contents/MacOS/BlockerApp"; then
    codesign --verify --strict "$app"
    same_app=true
fi
if ! $same_app && app_is_running; then
    die "Quit Blocker from its menu, then run this installer again to update it."
fi

mkdir -p "$apps" "$agents"
mkdir -p -m 700 "$state"
umask 077
staging=$(mktemp -d "$state/install.XXXXXX")
new_plist="$staging/$label.plist"
plutil -create xml1 "$new_plist"
plutil -insert Label -string "$label" "$new_plist"
plutil -insert ProgramArguments -array "$new_plist"
plutil -insert ProgramArguments.0 -string "$node" "$new_plist"
plutil -insert ProgramArguments.1 -string "$state/server.mjs" "$new_plist"
plutil -insert EnvironmentVariables -dictionary "$new_plist"
plutil -insert EnvironmentVariables.BLOCKER_DATA_FILE -string "$state/data.json" "$new_plist"
plutil -insert EnvironmentVariables.BLOCKER_PORT -string 4317 "$new_plist"
plutil -insert EnvironmentVariables.BLOCKER_MANAGED_DIRECTORY -string "$state" "$new_plist"
if [[ -f "$state/tailnet-host" ]]; then
    tailnet_host=$(cat "$state/tailnet-host")
    plutil -insert EnvironmentVariables.BLOCKER_TAILNET_HOST -string "$tailnet_host" "$new_plist"
fi
plutil -insert RunAtLoad -bool YES "$new_plist"
plutil -insert KeepAlive -bool YES "$new_plist"
plutil -insert StandardErrorPath -string "$state/backend-error.log" "$new_plist"
plutil -lint "$new_plist"
if ! $same_app; then
    ditto "$release" "$staging/Blocker.app"
    codesign --verify --strict "$staging/Blocker.app"
fi

if ! $active || ! cmp -s "$new_plist" "$plist" ||
   ! cmp -s "$root/backend/server.mjs" "$state/server.mjs" ||
   ! cmp -s "$root/backend/report.mjs" "$state/report.mjs" ||
   ! cmp -s "$root/backend/lan.mjs" "$state/lan.mjs"; then
    if $active; then launchctl bootout "$service"; fi
    install -m 600 "$root/backend/"{server,report,lan}.mjs "$state/"
    mv "$new_plist" "$plist"
    launchctl bootstrap "$domain" "$plist"
fi

for attempt in {1..25}; do
    if [[ "$(curl -fsS --max-time 1 http://127.0.0.1:4317/api/health 2>/dev/null)" == '{"ok":true}' ]]; then
        healthy=true
        break
    fi
    sleep 0.2
done
[[ "${healthy:-false}" == true ]] || die "Blocker’s backend did not start. See $state/backend-error.log."

if ! $same_app; then
    if [[ -e "$app" ]]; then mv "$app" "$staging/Previous.app"; fi
    if ! mv "$staging/Blocker.app" "$app"; then
        if [[ -e "$staging/Previous.app" ]]; then mv "$staging/Previous.app" "$app"; fi
        die "Blocker could not be moved into $apps."
    fi
fi
rm -f "$new_plist"
rmdir "$staging" 2>/dev/null || true
if ! app_is_running; then open -g "$app"; fi
printf 'Blocker is running from %s. Click the Blocker icon in the menu bar.\n' "$app"
