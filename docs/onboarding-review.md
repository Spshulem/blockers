# First-run review

Reviewed native SwiftUI renders of the previous and new onboarding on macOS 27.3, using sample data. These captures verify hierarchy and layout; they are not a two-Mac accessibility or network-permission test.

| Step | Previous experience | Change |
| --- | --- | --- |
| 1. Guest opens Blocker | Started on Create with an always-visible server control | Opens on Join with the invite field first, persistent labels, an explicit Connect hint, and no server field for the bundled app |
| 2. Host creates a workspace | Create depended on a separately installed local service | Host a team starts the included backend and opens Team |
| 3. Host invites a teammate | A bare code did not say which Mac it reached | Share and copy invite enables local access and copies the address, certificate fingerprint, and membership code together |

Setup is one form for each person and one share action for the host. The normal guest path has two inputs and one submit. The OS controls Local Network and notification prompts. Test keyboard focus and VoiceOver in the live popover and handle both permission decisions on a second Mac before release.
