# Blocker menu UX review

This review traced the original SwiftUI menu at `cd6fb96` and the updated interaction paths in source. The workspace did not have a macOS GUI or Apple SDK; no native screens, key events, or accessibility settings were observed. The counts below describe the implementation and exclude opening the menu, typing, and first-run OS permission prompts.

| Job | Original path and friction | Updated path |
| --- | --- | --- |
| 1. Bring a teammate in | The owner landed on Settings and found the invite among device preferences. If the code was no longer held locally, rotating and copying were separate actions. | Creation lands on Team, where **Copy code** is the first task. **Create and copy** or **Rotate and copy** is one action; rotation explains that it invalidates the old code. Joining asks for a name and code. Server settings are available under a disclosure. |
| 2. Send a blocker | New → choose recipient → send, even with exactly one teammate. The optional URL competed with required fields. | New → send with one teammate. With several, use the picker or start with **Request…** next to a named teammate. The description is focused; the draft stays when you back out. The source link is disclosed separately, costing one click only when needed. |
| 3. Respond or follow up | Acknowledge, Resolve, and Poke were already one action, but equally weighted request cards slowed scanning. The UI waited for the next poll after a local action. | One action each. Unacknowledged blockers lead the inbox. Resolve and Poke remain next to each outgoing request. Local counts and rows use the server response; the other client still updates by polling. The notification action remains available where macOS surfaces it. |
| 4. Find what’s blocking the team | Team existed, but showed the same tall cards as the personal queue. | Team leads with a quiet list of requester → recipient, reason, and status. Invite and roster are separate from the queue. |
| 5. Understand the week | Time measures were separate but visually similar. | The two directions of working time are the first thing in Week, with elapsed acknowledgement averages in a separate group. Sources show per-request contributions. The report loads on entry. |
| 6. Control reminders and access | Invite controls, interruption preferences, and local session removal were in one section. | The gear opens local preferences, including the pill, notification permission, and quiet hours. Team owns invite management; revocation stays in the invite menu. Forgetting the device still requires confirmation. |

The menu uses the system menu-bar window, SF Symbols, system typography, and native segmented navigation. Liquid Glass is on primary actions and the floating pill when built with Xcode 26 and run on macOS 26. Content stays visually flat, with dividers and plain text. The pill uses an opaque surface with Reduce Transparency, and takes no keyboard or mouse focus by design. Status text accompanies symbols; full timestamps are available in hover help and accessibility labels.

To finish native QA, follow the two-client demo in the README and capture these states:

1. Owner’s first session on Team and recipient’s Join form. Check focus order and that permission handling allows the workspace to open.
2. Composer with one teammate, plus a third-profile test for the multi-person picker and Team’s direct request action. Verify **⌘N**, **⌘Return**, Escape, draft retention across menu close, and optional source focus.
3. Inbox before and after acknowledgement and resolution. Check immediate local feedback, the other client’s timestamp, poke cooldown, notification acknowledgement, and whether long names, source hosts, and a 240-character reason remain readable.
4. Team, Week, and Settings with realistic request data. Review light and dark appearances, Increase Contrast, Reduce Transparency, and VoiceOver labels and tab order. Verify that the pill stays visible without taking focus or intercepting clicks.
