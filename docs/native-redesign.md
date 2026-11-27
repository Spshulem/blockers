# Blocker on macOS 27

[Before and after](ux/redesign-comparison.jpg) · [Inbox, Team, Week, Settings, and the desktop reminder](ux/redesign-screens.jpg)

| Step | What changed | Interaction |
| --- | --- | --- |
| 1. Open Inbox | Unanswered blockers lead with a count and person, with the reason at the center of each row. The workspace name anchors the top. | One click on the menu bar icon. |
| 2. Send or reply | Inbox, Team, and Week sit in a floating glass bar. The new-blocker action stays at its right edge. The quick-send box keeps the teammate, optional link, and send control together. | With one teammate, type and press Return. Acknowledge and resolve are still inline. |
| 3. Scan Team and Week | Team uses a compact list of requester, recipient, and reason. Week separates working time from time to acknowledge and retains the source requests. | Each view is one click from Inbox. |
| 4. Keep a blocker visible | Settings reports the system alert style and opens macOS notification settings. The optional desktop reminder uses one glass panel and shows no names or descriptions. | Click the desktop reminder to open the request, or Inbox when more than one needs a reply. |

For alerts that stay onscreen, open **Blocker → Settings → Mac notifications → Open System Settings**, select **Blocker**, and choose **Persistent** (called **Alerts** on older macOS releases). A new installation requests that style by default. macOS retains control of the preference and whether Focus allows delivery.

For one reminder that tracks the actual queue, enable **Desktop reminder** in Blocker settings. It remains visible while the app is running and any incoming blocker is unanswered. It hides after the last one is acknowledged or resolved. It does not activate Blocker when it appears; clicking it explicitly opens Blocker. On earlier macOS releases the panel and navigation use system materials in place of Liquid Glass. The macOS 27.2 SDK marks both ActivityKit’s `Activity` and WidgetKit’s `ActivityConfiguration` unavailable for native macOS targets.

The captures use the app’s native SwiftUI views with sample requests, rendered on macOS 27.3. Offscreen captures show layout and contrast but do not prove how Liquid Glass refracts the live desktop. The automated checks cover the two-user round trip and reminder routing. A separate macOS smoke check showed the reminder window without changing which app had focus, then cleared it. Actual Notification Center persistence, its inline action, and VoiceOver still need desktop verification.
