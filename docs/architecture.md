# Blocker MVP architecture

The backend is a single Node HTTP process, with no dependencies or network services. It owns identities, invites, authorizations, request transitions, reports, and limits. The native SwiftUI client uses a menu-bar window; AppKit handles a click-through, non-activating floating panel, and UserNotifications handles system alerts and the acknowledgement action. The native app keeps polling in the background with the menu closed. Local actions apply their server-confirmed response immediately. Two-second snapshots bring in the other client’s changes, with backoff on errors. Reports refresh on opening Week or via Refresh.

## Authorization and data

- Creating a workspace creates its owner and a 24-hour random pairing code. Owners can revoke or rotate it. The code creates a new member with a distinct display name; it cannot access an existing session or authorize API reads or mutations. The server holds only the hash of the code; the owner can copy it from the same app session or rotate it after restarting.
- Each identity receives a different random bearer token. The server stores its hash and derives workspace and actor from the token. The Mac stores the token in Keychain. Display names are not independently verified.
- Workspace members can see open requests and reasons on the team view. Only participants see source links, and only their own resolved requests and reports. Only the recipient can acknowledge; only the requester can poke or resolve. Acknowledgement and resolution are independent, and retrying either preserves its original timestamp. This MVP has no member removal or server-side session revocation; forgetting the local session only removes it from that device.
- Source links must be absolute HTTP(S) URLs with a host, no embedded credentials or control characters, and a bounded length. They are never fetched by the server and open only when clicked in the client.
- The server binds to loopback and rejects unexpected Host headers and browser-origin requests. The client sends credentials only to a loopback URL and rejects API redirects. Use a local SSH port forward to reach the server from another Mac.
- Limits cover workspace creation and joins per IP, authenticated reads and writes per identity, and API traffic per IP. A request can be poked once every 15 minutes. Bodies, text fields, workspace rosters, and request history have hard caps.

## Storage and notification limits

Memory storage is the default. Optionally, one server process can atomically replace a local JSON file (mode 0600 on Unix) after each write. That file persists members, hashed credentials, and requests; treat request descriptions and links as private data. Do not share a data file across processes. This is a single-machine demo store with no backup, encryption, migrations, or recovery. Stopping a memory-only server discards all data; a persisted server restores sessions across restarts.

The client tracks seen open requests and the last reminder hour in per-profile preferences. It delivers local notifications for new unacknowledged requests and new pokes observed in snapshots. It batches hourly reminders during workspace work hours, outside the Mac’s quiet hours. macOS authorization and Focus settings govern how notifications are presented. The notification action uses the current Keychain identity and normal recipient-authorized API; a failed acknowledgement can be retried from the menu. The panel displays only the incoming count and ignores clicks.

The MVP has no message integrations, remote push, production hosting, account recovery, or animated attention effects.
