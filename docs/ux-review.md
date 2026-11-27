# Blocker menu UX review

This review traces the original SwiftUI menu at `cd6fb96` and the interaction changes through `f1ba78d` and the current build. For this pass, the baseline and updated SwiftUI views were captured on macOS 27.3 with Xcode 27.2 and inspected in light and dark appearances. The captures use real app views hosted offscreen with sample data seeded through the local backend; they don’t show Notification Center or how the popover refracts a live desktop. The interaction counts are from the implemented paths and exclude opening the menu, typing, and first-run OS permission prompts.

[Before and after](ux/native-comparison.jpg) · [Eight captured views](ux/native-review.jpg)

| Job | Original path and friction | Updated path |
| --- | --- | --- |
| 1. Bring a teammate in | The owner landed on Settings and found the invite among device preferences. If the code was no longer held locally, rotating and copying were separate actions. | Creation lands on Team, where **Copy code** is the first task. **Create and copy** or **Rotate and copy** is one action; rotation explains that it invalidates the old code. Joining asks for a name and code. Server settings are available under a disclosure. |
| 2. Send a blocker | New → choose recipient → send, even with exactly one teammate. The optional URL competed with required fields. | One teammate: focus **To [name]**, type, and press Return without leaving the inbox. This saves a view change and replaces the Send click with a keypress; the mouse-only path still takes two clicks. The link button carries the same draft into the full composer. With several teammates, **New blocker** opens focused search; Return accepts one clear match, and an ambiguous search requires a choice. **Request…** still addresses the composer directly from Team. **Resume draft** appears when the composer contains unfinished text or a link. |
| 3. Respond or follow up | Acknowledge, Resolve, and Poke were already one action, but equally weighted request cards slowed scanning. The UI waited for the next poll after a local action. | One action each. Unacknowledged blockers lead the inbox. Empty sections no longer push active work down. Resolve and Poke remain next to each outgoing request. Local counts and rows use the server response; the other client still updates by polling. The notification’s Acknowledge action stays one step. Clicking the notification body now opens that exact blocker, so there’s no inbox search before acknowledging or opening its source. Clicking a summary goes straight to Inbox. |
| 4. Find what’s blocking the team | Team existed, but showed the same tall cards as the personal queue. | Team leads with a quiet list of requester → recipient, reason, and status. Invite and roster are separate from the queue. |
| 5. Understand the week | Time measures were separate but visually similar. | The two directions of working time are the first thing in Week, with elapsed acknowledgement averages in a separate group. Sources show per-request contributions. The report loads on entry. |
| 6. Control reminders and access | Invite controls, interruption preferences, and local session removal were in one section. | The gear opens local preferences, including the pill, notification permission, and quiet hours. Team owns invite management; revocation stays in the invite menu. Forgetting the device still requires confirmation. |

The menu uses an AppKit status item and popover, SF Symbols, system typography, and native segmented navigation. On macOS 26, the primary action and Settings share a native glass container; the floating pill uses a separate glass surface. Xcode 26 is needed for these treatments. The quick send and search fields have visible focus outlines. The roster search row distinguishes pointer hover from keyboard selection. Content stays visually flat, with dividers and plain text. The pill uses an opaque surface with Reduce Transparency, and takes no keyboard or mouse focus by design. Status text accompanies symbols; full timestamps are available in hover help and accessibility labels.

## Findings from the native captures

| Step | What the capture showed | Change or remaining check |
| --- | --- | --- |
| 1. Workspace setup | The form shows only the default path; connection settings stay under a disclosure. The panel was shortened from 385 to 330 pt. | First-run notification permission still needs a real interactive check. |
| 2. Inbox and send | The original resting inbox was 485 pt tall, with the quick field far below its only content. The Settings glyph was hard to see in light mode. | Quiet inbox is 252 pt. The gear uses an interactive glass surface with the system label color, and the active inbox keeps room for requests. |
| 3. Recipient search | Native capture shows the focused search field, result names, and keyboard hint together. | Arrow navigation and VoiceOver announcements still need interactive checks. |
| 4. Team | Requester, recipient, reason, and status are visible in one row group. | Invitations stay easy to find for new owners; larger teams may scroll to the roster. |
| 5. Week | Working time and acknowledgement time are visually separate; dark source links were too subdued. | Links now use an appearance-aware accent. The data shown is from the seeded local backend. |
| 6. Settings and alert detail | Full-height panels left a lot of space below one or two actions. | Settings is 355 pt and the blocker detail is 300 pt, with scrolling available for longer text. |

To finish interactive QA, follow the two-client demo in the README:

1. Owner’s first session on Team and recipient’s Join form. Check focus order and that permission handling allows the workspace to open.
2. Quick send with one teammate: verify Return only sends from the field, **To [name]** stays visible, and the link button carries the existing draft into the full composer. Add a third profile for multi-person search: test case and accent differences, ambiguous prefixes, arrow keys on macOS 14+, and the direct Team action. Verify **⌘N**, **⌘Return**, Escape, draft retention across menu close, and optional source focus.
3. Inbox before and after acknowledgement and resolution. Check immediate local feedback, the other client’s timestamp, poke cooldown, notification delivery, pressing Acknowledge directly, clicking an individual notification to open its detail, clicking a summary to open Inbox, and whether long names, source hosts, and a 240-character reason remain readable.
4. Team, Week, and Settings with realistic request data. Review light and dark appearances, Increase Contrast, Reduce Transparency, and VoiceOver labels and tab order. Verify that the pill stays visible without taking focus or intercepting clicks.
