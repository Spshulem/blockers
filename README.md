# Blocker

Blocker is a native macOS menu bar app for tracking what teammates are waiting on. One Mac hosts a workspace; teammates join with their name and an invite code. You don’t need a Blocker account or a cloud backend.

[**Get Blocker from GitHub Releases →**](https://github.com/Spshulem/blockers/releases) · macOS 13 or later · [About automatic updates](docs/distribution.md)

No signed installer is available yet. To try a build from source, follow the steps below.

## Join an existing workspace

**Have Blocker?** Open it, choose **Join a team**, paste the full invite code from your teammate, enter your name, and click **Join workspace**. Stay on their Wi-Fi or Ethernet network for a local invite, or connect to the same Tailscale network for a Tailscale invite. You don’t need to start a server. If macOS asks for Local Network access, choose **Allow**.

**Need Blocker?** Check [GitHub Releases](https://github.com/Spshulem/blockers/releases) for the signed Mac app. There’s no signed download yet. If you have Xcode and want to try it now, build just the guest app in Terminal:

```sh
git clone https://github.com/Spshulem/blockers.git
cd blockers
./scripts/build-macos-app.sh
open "$PWD/dist/Blocker-Blocker.app"
```

After opening the app, click the Blocker icon in the menu bar and use **Join a team**. This guest build doesn’t need Node. Ask the host for a fresh code if yours has expired.

**Inviting someone?** In Blocker, open **Team → Invite teammates**. Use **Copy code** for someone on your Tailscale network. For someone on the same Wi-Fi or Ethernet, choose **Share and copy invite**; if Tailscale sharing is already configured, choose **… → Share and copy local invite**. If Blocker offers **Rotate and copy**, it replaces the old code without signing out anyone who has already joined. Send the entire code privately, together with a link to this section.

## Start or join on the same network

1. Open Blocker. On the first Mac, select **Host a team**, enter your name and a workspace name, then choose **Create workspace**.
2. In **Team**, select **Share and copy invite**. Share the entire code directly with your teammate. Leave Blocker running and the host Mac awake.
3. On the guest Mac, connect to the same Wi-Fi or Ethernet network. Open Blocker, paste the code, enter your name, and choose **Join workspace**. Allow Local Network access if macOS asks.

The app includes the host runtime in release builds. Neither person installs Node or Tailscale for this flow. Use Tailscale if the Macs are on different networks, or if a Wi-Fi network prevents devices on it from reaching one another. Read [what happens when a Mac is offline](docs/architecture.md#who-needs-to-be-online).

To build that same standalone app locally on a Mac with Xcode, run:

```sh
BLOCKER_BUNDLE_HOST=1 ./scripts/build-macos-app.sh
open "$PWD/dist/Blocker-Blocker.app"
```

The first build downloads the pinned Node runtime. Teammates need only the finished app. A build from source can check GitHub for changes. It updates by rebuilding.

## Share a workspace over Tailscale from another network

On **one Mac**, set up the host with the source installer below, then connect Tailscale. The tailnet needs MagicDNS and HTTPS certificates enabled, and its access rules need to let the teammates reach this Mac on TCP 8443. Then run:

```sh
./scripts/share-over-tailscale.sh enable
```

Keep that Mac awake, connected, and signed in. In Blocker, open **Team → Copy code**. The copied code now includes the host; send the entire string. If the app only shows **Rotate and copy**, that creates a fresh code and revokes the old one. Existing sessions stay intact.

On a **teammate’s Mac**, install/open Blocker and connect to the same tailnet. In Blocker, paste the full code, enter a display name, and choose **Join workspace**. No Node, backend, SSH account, or manual URL is needed on the guest. Being on Tailscale gives network reachability; Blocker only adds someone to the workspace after they present an active code. On the host, `./scripts/share-over-tailscale.sh disable` removes Blocker’s Serve route and restores local-only access. Tailscale never uses public Funnel for this setup. To share a same-network code from a host with Tailscale enabled, use **Team → … → Share and copy local invite**.

## Install the host LaunchAgent from source

From the repo root on a Mac with Xcode 15 or later and Node.js 22 or later:

```sh
./scripts/install-macos-app.sh
```

The installer builds and signs `~/Applications/Blocker.app`, starts the local backend for your macOS user, and launches Blocker. Click the Blocker icon in the menu bar, reopen the app from Finder, or run `open "$HOME/Applications/Blocker.app"`. Choose **Create workspace** to start, or **Join workspace** if you already have an invite. There is no demo workspace in the installed app.

The backend uses only `127.0.0.1:4317`. It runs while you’re signed in to macOS and stores the workspace at `~/Library/Application Support/Blocker/data.json`. The app itself opens on demand; leave it running to get notifications. If your shell selects an older Node, set `BLOCKER_NODE` to the absolute path of Node 22 or later when running the installer. To update, quit Blocker from its menu, then rerun the command. Updates retain the workspace data and the login in Keychain. macOS may ask you to allow the newly signed app to read that login.

### Update a local build

Click the Blocker icon in the menu bar, then **Settings → Updates → Check for Updates…**. If you installed from source, Blocker checks GitHub for a different revision and shows the installed revision when it’s known. It does not run or install code from GitHub automatically.

If you used the host installer, choose **Quit Blocker** in Settings, then run these commands from the same checkout:

```sh
git pull --ff-only
BLOCKER_BUNDLE_HOST=1 ./scripts/install-macos-app.sh
```

Pass the same `BLOCKER_NODE` setting you used to install if Node isn’t on your PATH. If you only built the app from source, quit, pull, and rerun the standalone build command above. Both paths keep your workspace and session. A signed release installed from GitHub will use the same **Check for Updates…** button and can update automatically.

## Run the two-user demo

You need macOS 13 or later, Xcode 15 or later (with its command-line tools selected), and Node.js 22 or later. Use Xcode 26 and macOS 26 or later for Liquid Glass; on older macOS versions the menu uses standard SwiftUI controls and materials. Run these commands at the repo root on the Mac. If you’ve installed Blocker and want to demo with its data, skip Terminal 1 and use the existing backend. To keep demo data separate on that Mac, set `BLOCKER_PORT=4320` in Terminal 1 and set each test profile’s **Advanced connection** to `http://localhost:4320` during onboarding.

**Terminal 1 — shared backend:**

```sh
BLOCKER_DATA_FILE="$PWD/backend/data.json" npm start
```

Check it from a second terminal: `curl http://localhost:4317/api/health` should return `{"ok":true}`.

**Terminal 2 — separate Alice and Bob app instances:**

```sh
./scripts/build-macos-app.sh Alice
./scripts/build-macos-app.sh Bob
open -n "$PWD/dist/Blocker-Alice.app"
open -n "$PWD/dist/Blocker-Bob.app"
```

The build script makes locally signed app bundles. Use the bundles for notification testing. Each has its own bundle ID, Keychain entry, settings, and menu-bar icon. To tell them apart during setup, launch only Alice first, then launch Bob after creating the workspace. Both use `http://localhost:4317`.

1. In Alice, select **Host a team**, use display name **Alice** and workspace name **Demo team**, then choose Allow when macOS asks for notifications. **Team** opens with the invite code. Click **Copy code**.
2. In Bob, choose **Join workspace**, use display name **Bob**, paste the code, and allow notifications. Bob appears in Alice’s **Team** tab.
3. In Alice’s **Inbox**, type `Need sign-off on the release notes` in the field labeled **To Bob** and press **Return**. For a linked request, use the link button beside **To Bob** to carry the draft into the composer and add `https://example.com/tickets/42`. You can also open the full composer with **⌘N** and send with **⌘Return**. In a workspace with several teammates, the full composer opens with name search focused. Both instances update within about two seconds while connected. Open **Team** to see Alice → Bob and the reason.
4. In Bob’s gear menu (**Settings**), confirm **Desktop reminder** is on. It is on by default. Check that it stays visible while you type in another app. Tap it to open the request. Under **Mac notifications**, open System Settings and pick the persistent alert style for Blocker if it isn’t already selected. In Alice, click **Poke** to send Bob another alert for the same request. Alice can poke again after 15 minutes.
5. Click Bob’s notification body to open that specific blocker, or expand the notification and choose **Acknowledge**. The inbox and blocker detail also have an **Acknowledge** button. Alice sees the timestamp appear without refreshing. Bob’s desktop reminder disappears when no other request needs a reply.
6. Click **Resolve** in Alice. Both counts fall and the team row disappears. **Recently resolved** shows the closed request. In either instance open **Week** and refresh to see acknowledgement time, working time, and the source request. Outside workspace work hours, the waiting contribution can be zero.
7. In Alice’s **Team** tab, open the **…** menu under **Invite teammates** and revoke the invite code. The old code should fail in a fresh local profile, but Bob stays signed in. To check with a third profile, run `./scripts/build-macos-app.sh Charlie` and `open -n "$PWD/dist/Blocker-Charlie.app"`.

Use the local sharing or Tailscale instructions above for two Macs. An SSH tunnel is also available if Tailscale isn’t set up. With SSH access already available to the host Mac, run the following on Bob’s Mac and keep the tunnel open:

```sh
ssh -N -L 4317:127.0.0.1:4317 USER@HOST
```

Both apps still point to `http://localhost:4317`. The backend binds to `127.0.0.1`; no public endpoint or LAN exposure is needed. If port 4317 is occupied, set `BLOCKER_PORT` before starting the server and use the corresponding local URL in both apps.

With no `BLOCKER_DATA_FILE` the server keeps everything in memory; restarting clears workspaces and sessions. To redo the demo against a fresh server, choose **Settings → Forget this device** in each app and start a server using a new data file (or start it without a file). A forgotten identity cannot be recovered in this MVP.

## What the app measures

- **Time to acknowledge:** average elapsed time from creation to acknowledgement, separately for sent and received requests acknowledged during the last seven days.
- **Working time waiting:** summed request time up to resolution (or now for open blockers), clipped to the last seven days and to weekday 09:00–17:00 in the workspace time zone. Overlapping requests count separately. **Week** lists the underlying requests and each contribution.
- **Reminders:** one batch per work hour when any open incoming request is at least an hour old. Defaults to quiet from 18:00 to 08:00 in the Mac’s time zone. Set both hours equal to turn quiet hours off. Quiet hours apply to batched reminders; new requests and pokes can alert immediately.

## Checks and gaps

```sh
npm test
npm run verify:swift
# On a Mac connected to a private network:
npm run verify:swift -- --lan
./scripts/verify-macos-standalone.sh
```

The Node tests open a real server and verify the local TLS listener, workspace isolation, and multiple independent identities. The Swift check starts a disposable server, runs the same API client code used by the macOS app under two identities, and checks reminder batching and quiet hours with a fixed clock. On macOS it also runs two native app models against that server to verify live synchronization and that idle polls don’t republish unchanged data. The LAN variant adds a Swift two-identity workflow over certificate-pinned HTTPS and checks that a wrong pin is rejected. Swift is required for the Swift checks.

On macOS 27.3 with Xcode 27.2, the signed install passed, the backend responded on loopback, and reopening Blocker made its live popover appear. The SwiftUI views were also rendered and inspected with sample requests. Real Notification Center clicks, live desktop transparency, keyboard and VoiceOver behavior, and a two-Mac run remain manual checks. Notifications and reminders require the app to be running; reconnecting catches up to current open requests, rather than replaying every event missed while offline. The optional source accepts HTTP(S) links, including Slack, webmail, and tickets. Sending messages through Slack or email is deferred.

See the [first-run review](docs/onboarding-review.md), the [native redesign](docs/native-redesign.md), the [Mac QA checklist](docs/ux-review.md), and the [architecture](docs/architecture.md).
