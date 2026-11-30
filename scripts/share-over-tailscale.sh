#!/usr/bin/env bash
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || die 'Run this on the host Mac.'
[[ "${1:-}" == enable || "${1:-}" == disable ]] && [[ $# -eq 1 ]] || die "Usage: $0 enable|disable"
command=$1
tailscale=${BLOCKER_TAILSCALE_BIN:-$(command -v tailscale || true)}
tailscale=${tailscale:-/Applications/Tailscale.app/Contents/MacOS/Tailscale}
[[ -x "$tailscale" ]] || die 'Install and connect Tailscale on the host Mac first.'

state="$HOME/Library/Application Support/Blocker"
plist="$HOME/Library/LaunchAgents/local.blocker.backend.plist"
domain="gui/$(id -u)"
service="$domain/local.blocker.backend"
route="$state/tailnet-host"
[[ -f "$plist" && ! -L "$plist" ]] && [[ "$(plutil -extract ProgramArguments.1 raw "$plist")" == "$state/server.mjs" ]] ||
    die 'Install the Blocker host backend with ./scripts/install-macos-app.sh first.'
[[ ! -L "$route" ]] || die 'The Blocker sharing setting must be a regular file.'
node=$(plutil -extract ProgramArguments.0 raw "$plist")
port=8443
target=http://127.0.0.1:4317

host=$("$tailscale" status --json | "$node" -e '
const j = JSON.parse(require("fs").readFileSync(0));
const host = j.Self?.DNSName?.replace(/\.$/, "");
if (j.BackendState !== "Running" || !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net$/.test(host ?? "")) process.exit(1);
console.log(host);
') || die 'Connect Tailscale and enable MagicDNS on this tailnet first.'
if [[ "$command" == enable ]]; then
    "$tailscale" status --json | "$node" -e '
const j = JSON.parse(require("fs").readFileSync(0));
if (!(j.CertDomains ?? []).includes(process.argv[1])) process.exit(1);
' "$host" || die 'Enable HTTPS certificates in the Tailscale admin console first.'
fi

known=''
if [[ -f "$route" ]]; then known=$(cat "$route"); fi
serve_config=$("$tailscale" serve status --json)
status=$(printf '%s' "$serve_config" | "$node" -e '
const text = require("fs").readFileSync(0, "utf8");
const c = (text.trim() ? JSON.parse(text) : null) ?? {};
const [host, port, target] = process.argv.slice(1), address = host + ":" + port;
const onPort = key => key.endsWith(":" + port);
const web = Object.keys(c.Web ?? {}).filter(onPort);
if (Object.keys(c.AllowFunnel ?? {}).some(k => onPort(k) && c.AllowFunnel[k])) console.log("funnel");
else if (web.length === 1 && web[0] === address && c.TCP?.[port]?.HTTPS === true
  && Object.keys(c.Web[address].Handlers ?? {}).length === 1
  && c.Web[address].Handlers["/"]?.Proxy?.replace(/\/$/, "") === target) console.log("blocker");
else if (c.TCP?.[port] || web.length) console.log("occupied");
else console.log("empty");
' "$host" "$port" "$target")
[[ "$status" != funnel && "$status" != occupied ]] || die "Tailscale port $port is occupied. Blocker won’t change it."
if [[ "$status" == blocker && "$known" != "$host" ]]; then
    die "A matching Tailscale route already exists and isn’t managed by Blocker. Leave it in place or remove it explicitly first."
fi

umask 077
stage=$(mktemp -d "$state/share.XXXXXX")
cp -p "$plist" "$stage/previous.plist"
cp -p "$plist" "$stage/next.plist"
plutil -remove EnvironmentVariables.BLOCKER_TAILNET_HOST "$stage/next.plist" 2>/dev/null || true
if [[ "$command" == enable ]]; then
    plutil -insert EnvironmentVariables.BLOCKER_TAILNET_HOST -string "$host" "$stage/next.plist"
fi
plutil -lint "$stage/next.plist" >/dev/null

reload() {
    if launchctl print "$service" >/dev/null 2>&1; then launchctl bootout "$service" || return 1; fi
    launchctl bootstrap "$domain" "$plist" || return 1
    for attempt in {1..30}; do
        if curl -fsS --max-time 1 "$target/api/health" >/dev/null 2>&1; then return 0; fi
        sleep 0.25
    done
    return 1
}

if [[ "$command" == disable && "$status" == blocker ]]; then
    "$tailscale" serve --https="$port" off
fi

if ! cmp -s "$stage/next.plist" "$plist"; then
    install -m 600 "$stage/next.plist" "$plist"
    if ! reload; then
        install -m 600 "$stage/previous.plist" "$plist"
        reload || true
        die 'Blocker’s backend did not restart. The previous configuration was restored.'
    fi
fi

if [[ "$command" == enable ]]; then
    if [[ "$status" == empty ]] && ! "$tailscale" serve --bg --https="$port" "$target"; then
        install -m 600 "$stage/previous.plist" "$plist"
        reload || true
        die 'Tailscale Serve could not start. The previous Blocker configuration was restored.'
    fi
    printf '%s\n' "$host" > "$route"
    printf 'Blocker is on your tailnet. In Blocker, use Team → Copy code.\n'
else
    if [[ -f "$route" ]]; then mv "$route" "$stage/disabled-host"; fi
    printf 'Blocker is back to local access. Workspace data and identities were kept.\n'
fi
