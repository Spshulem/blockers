# Distributing Blocker for macOS

The [source repository](https://github.com/Spshulem/blockers) is private. Distribution builds check for and install signed updates with Sparkle. In Blocker, **Settings → Updates** offers **Check for Updates…** and switches for background checks and automatic installation, both on by default. A local build has no updater. Each tester starts by installing a distribution build once.

Keep the source private and publish a separate, public GitHub repository for downloads and the appcast (for example, `Spshulem/blocker-downloads`). If the source is intentionally made public instead, that repository can serve both purposes. A public release lets anyone with the link download the binary. GitHub receives release files and update requests, never workspace data. A private GitHub Release needs authentication; do not put a GitHub token in the app or its feed.

## Prepare a release

You need Xcode, a **Developer ID Application** identity from an existing Apple Developer team, and a `notarytool` Keychain profile. The release package uses hardened runtime, notarization, and a stapled ticket. The Mac used for local development did not have a Developer ID identity available. The staging script checks for the identity before building or submitting anything.

Generate the Sparkle signing key once on the release Mac. This keeps the private key in its Keychain. Keep a secure backup and reuse the same key for every build in this channel.

```sh
sparkle_dir=$(./scripts/fetch-sparkle.sh)
"$sparkle_dir/bin/generate_keys" --account blocker-release
```

After selecting the public download repository and setting up a notarization profile:

```sh
export BLOCKER_UPDATE_REPO='Spshulem/blocker-downloads'
export BLOCKER_DEVELOPER_ID='Developer ID Application: YOUR NAME (TEAMID)'
export BLOCKER_NOTARY_PROFILE='BlockerNotary'
# Optional: export BLOCKER_RELEASE_NOTES="$PWD/path/to/notes.md"
./scripts/package-macos-release.sh 0.2.0 2
```

Use a higher numeric build number for each release; Sparkle compares that number. Keep the bundle ID and public feed URL stable. The script stages a universal app ZIP and signed `appcast.xml` in a fresh `dist/release-*/release-assets/` directory. It calls Apple for notarization, but does not push tags, upload to GitHub, or publish.

To stage the first GitHub release for review, initialize the chosen download repository with a README, then run:

```sh
gh release create v0.2.0 /path/to/release-assets/Blocker-0.2.0.zip /path/to/release-assets/appcast.xml \
  --repo "$BLOCKER_UPDATE_REPO" --draft --title 'Blocker 0.2.0' --notes-file /path/to/release-notes.md
```

Publish the approved draft as a regular latest release. Sparkle checks `https://github.com/OWNER/REPO/releases/latest/download/appcast.xml`; the signed feed refers to the ZIP at its specific tag. Upload the ZIP and appcast together. Any edits to the appcast or ZIP after signing require regenerating the feed.

Run `./scripts/verify-macos-updates.sh` to verify with a temporary key and loopback feed. On macOS 27.3, Sparkle found the signed update, rejected the changed feed, and replaced the disposable build 1 with build 2. A notarized install and an update from GitHub on a second Mac remain release checks.

## What to share with a tester

Share the ZIP link and the workspace joining instructions separately. Access to the download does not grant access to a workspace. App updates only replace the app bundle. The backend, its data file, and the session in Keychain are separate. Existing locally signed installations may ask for Keychain access when switching to the Developer ID build.
