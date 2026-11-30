#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -s)" == Darwin ]] || { printf 'Run this check on macOS.\n' >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
sparkle=$("$root/scripts/fetch-sparkle.sh")
stage=$(mktemp -d "$root/dist/update-smoke.XXXXXX")
export BLOCKER_SPARKLE_DIR="$sparkle" BLOCKER_UPDATE_TEST=1 BLOCKER_BUNDLE_HOST=1
umask 077
mkdir -p "$stage"/{feed,probe/client/BlockerApp,probe/scripts,current,next}
server=''
cleanup() {
    if [[ -n "$server" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -f "$stage/test-key.txt"
}
trap cleanup EXIT

BLOCKER_UPDATE_PUBLIC_KEY=$(swift -e '
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
let seed = key.rawRepresentation.base64EncodedData()
try seed.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
' "$stage/test-key.txt")
export BLOCKER_UPDATE_PUBLIC_KEY

/usr/bin/python3 -u - "$stage/feed" "$stage/port" > "$stage/http.log" 2>&1 <<'PY' &
import http.server
import pathlib
import sys
from functools import partial

class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

handler = partial(Handler, directory=sys.argv[1])
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
    pathlib.Path(sys.argv[2]).write_text(str(server.server_port))
    server.serve_forever()
PY
server=$!
for attempt in {1..30}; do
    if [[ -s "$stage/port" ]]; then break; fi
    sleep 0.2
done
port=$(cat "$stage/port")
export BLOCKER_UPDATE_FEED="http://127.0.0.1:$port/appcast.xml"

rsync -a --exclude .build --exclude .swiftpm "$root/client/BlockerApp/" "$stage/probe/client/BlockerApp/"
cp "$root/scripts/"{build-macos-app.sh,fetch-node.sh,render-macos-icon.swift} "$stage/probe/scripts/"
mkdir "$stage/probe/backend"
cp "$root/backend/"{server,report,lan}.mjs "$stage/probe/backend/"
cp "$root/tests/updater-probe.swift" "$stage/probe/client/BlockerApp/Sources/BlockerApp/BlockerApp.swift"
profile="UpdateQA$(uuidgen | cut -d- -f1)"
old="$stage/current/BlockerQA.app"
next="$stage/next/BlockerQA.app"
for version in 1 2; do
    app="$old"
    if [[ "$version" == 2 ]]; then app="$next"; fi
    BLOCKER_VERSION="1.0.$version" BLOCKER_BUILD_NUMBER="$version" BLOCKER_APP_OUTPUT="$app" \
        "$stage/probe/scripts/build-macos-app.sh" "$profile"
done
ditto -c -k --keepParent "$next" "$stage/feed/BlockerQA.zip"
"$sparkle/bin/generate_appcast" --ed-key-file "$stage/test-key.txt" --maximum-deltas 0 \
    --download-url-prefix "http://127.0.0.1:$port/" "$stage/feed"
"$sparkle/bin/sign_update" --verify --ed-key-file "$stage/test-key.txt" "$stage/feed/appcast.xml"

probe="$old/Contents/MacOS/BlockerApp"
BLOCKER_PROBE_ACTION=find "$probe"
cp "$stage/feed/appcast.xml" "$stage/valid.xml"
/usr/bin/perl -pi -e 's@</rss>@<!-- changed after signing --></rss>@' "$stage/feed/appcast.xml"
BLOCKER_PROBE_ACTION=reject "$probe"
cp "$stage/valid.xml" "$stage/feed/appcast.xml"

BLOCKER_PROBE_ACTION=install "$probe"
for attempt in {1..40}; do
    if [[ "$(plutil -extract CFBundleVersion raw "$old/Contents/Info.plist" 2>/dev/null || true)" == 2 ]]; then
        codesign --verify --deep --strict "$old"
        printf 'Sparkle replaced the disposable build 1 with signed build 2. HTTP log: %s\n' "$stage/http.log"
        exit 0
    fi
    sleep 0.25
done
printf 'Sparkle did not install build 2. HTTP log: %s\n' "$stage/http.log" >&2
exit 1
