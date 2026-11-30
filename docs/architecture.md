# Blocker MVP architecture

The backend is a single Node HTTP process, with no dependencies or network services. It owns identities, invites, authorizations, request transitions, reports, and limits. The interface is SwiftUI, hosted in an AppKit status item and popover. AppKit also hosts the optional floating reminder; appearing and updating leave keyboard focus alone. UserNotifications handles alerts, the background acknowledgement action, and opening the matching request. The app activates after an explicit click on the status item, notification, or reminder, or when reopened from Finder. The native app keeps polling in the background with the menu closed. Local actions apply their server-confirmed response immediately. Two-second snapshots bring in the other client’s changes, with backoff on errors. Reports refresh on opening Week or via Refresh.

## Who needs to be online?

| Situation | What happens today |
| --- | --- |
| Recipient’s Mac is asleep or Blocker is closed | The reachable backend can still accept and save the request. An open request appears when the recipient reconnects and can alert then. |
| The backend Mac is asleep or unreachable | Clients cannot send, join, or sync. The current app does not queue a send for later delivery. Saved drafts can be sent once the connection is back. |
| Both Macs and the shared backend are reachable | Changes show up in the other client on the next poll. Tailscale Serve routes the guest’s HTTPS traffic to the host’s loopback backend. |

For a small beta, start with a Mac that stays awake, one persistent data file, and [Tailscale Serve](https://tailscale.com/kb/1242/tailscale-serve). Tailscale can connect the devices directly or relay encrypted network traffic when direct connections fail. Blocker still stores and syncs from one host Mac. Its local service remains on loopback. The host uses TCP 8443 on the private tailnet and never configures Funnel. Tailnet administrators can restrict access to that port using their own Tailscale grants. A Tailscale HTTPS certificate lists the machine's Tailscale DNS name in public certificate transparency logs; this does not grant network access or publish workspace data.

Pure peer to peer can avoid a shared host if both Macs can directly reach each other and it is acceptable to wait for them both to come online. It would need a different design for discovery, device authentication, and sync. Reliable delivery while either Mac is down needs a third device or relay that can store the request. GitHub Releases are for app files and are unrelated to this decision.

## Authorization and data

- Creating a workspace creates its owner and a 24-hour random pairing code. Owners can revoke or rotate it. The code creates a new member with a distinct display name; it cannot access an existing session or authorize API reads or mutations. The server holds only the hash of the code; the owner can copy it from the same app session or rotate it after restarting.
- Each identity receives a different random bearer token. The server stores its hash and derives workspace and actor from the token. The Mac stores the token in Keychain. Display names are not independently verified.
- Workspace members can see open requests and reasons on the team view. Only participants see source links, and only their own resolved requests and reports. Only the recipient can acknowledge; only the requester can poke or resolve. Acknowledgement and resolution are independent, and retrying either preserves its original timestamp. This MVP has no member removal or server-side session revocation; forgetting the local session only removes it from that device.
- Source links must be absolute HTTP(S) URLs with a host, no embedded credentials or control characters, and a bounded length. They are never fetched by the server and open only when clicked in the client.
- The server binds to loopback and rejects browser-origin requests, forwarded requests for unexpected hosts, and remote workspace creation. The client accepts loopback HTTP and certificate-validated HTTPS to an exact Tailscale DNS host on port 8443, and rejects API redirects. For legacy clients, an SSH port forward still works. Tailscale identity headers are not used as credentials. Access to the tailnet never creates workspace membership.
- Limits cover workspace creation and joins per IP, authenticated reads and writes per identity, and API traffic per IP. A request can be poked once every 15 minutes. Bodies, text fields, workspace rosters, and request history have hard caps.

## Storage and notification limits

Memory storage is the default. Optionally, one server process can atomically replace a local JSON file (mode 0600 on Unix) after each write. That file persists members, hashed credentials, and requests; treat request descriptions and links as private data. Do not share a data file across processes. This is a single-machine demo store with no backup, encryption, migrations, or recovery. Stopping a memory-only server discards all data; a persisted server restores sessions across restarts.

The client tracks seen open requests and the last reminder hour in per-profile preferences. It delivers local notifications for new unacknowledged requests and new pokes observed in snapshots. A poke replaces the alert for that request. The app asks macOS for persistent alerts by default; the user controls the actual style, permissions, and Focus in System Settings. Hourly reminders are batched during work hours, outside the Mac’s quiet hours. The notification action uses the current Keychain identity and normal recipient-authorized API; a failed acknowledgement can be retried from the menu. A notification click opens a particular received request, while a summary opens Inbox. The routing payload is scoped to the active workspace and recipient and is matched against the viewer’s current request data. The desktop reminder shows only a count of requests that still need a reply. Clicking it opens the same scoped destination. Acknowledging or resolving the last such blocker removes it.

The MVP has no message integrations, remote push, production hosting, account recovery, or animated attention effects.
