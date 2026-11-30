#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -s)" == Darwin ]] || { printf 'Run this check on macOS.\n' >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
BLOCKER_BUNDLE_HOST=1 "$root/scripts/build-macos-app.sh" StandaloneQA
app="$root/dist/Blocker-StandaloneQA.app"
node="$app/Contents/Helpers/blocker-node"
codesign --verify --deep --strict "$app"
architecture=$(xcrun lipo -archs "$node")
[[ "$architecture" == *arm64* && "$architecture" == *x86_64* ]]

umask 077
stage=$(mktemp -d "$root/dist/standalone-smoke.XXXXXX")
port=$("$node" --jitless -e '
const server = require("node:net").createServer();
server.listen(0, "127.0.0.1", () => { console.log(server.address().port); server.close(); });
' 2>/dev/null)
BLOCKER_DATA_FILE="$stage/data.json" BLOCKER_MANAGED_DIRECTORY="$stage" BLOCKER_PARENT_PID=$$ BLOCKER_PORT="$port" \
    "$node" --jitless "$app/Contents/Resources/BlockerHost/server.mjs" > "$stage/server.log" 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true; wait "$host" 2>/dev/null || true' EXIT
for attempt in {1..25}; do
    health=$(curl -fsS --max-time 1 "http://127.0.0.1:$port/api/health" 2>/dev/null || true)
    [[ "$health" != '{"ok":true}' ]] || break
    sleep 0.2
done
[[ "$health" == '{"ok":true}' ]]
curl -fsS --max-time 3 "http://127.0.0.1:$port/api/workspaces" -H 'Content-Type: application/json' \
    --data '{"workspaceName":"Bundled QA","displayName":"QA host","timeZone":"UTC"}' > /dev/null
[[ -s "$stage/data.json" ]]
printf 'The signed universal helper created a disposable workspace without system Node.\n'
