import AppKit
import SwiftUI

@MainActor
final class AttentionPill {
    private var panel: NSPanel?
    private var previousCount = 0

    func update(count: Int) {
        guard count != previousCount else { return }
        previousCount = count
        guard count > 0 else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        let size = NSSize(width: 224, height: 38)
        if panel == nil {
            guard let screen = NSScreen.main ?? NSScreen.screens.first else {
                previousCount = 0
                return
            }
            let frame = screen.visibleFrame
            let window = NSPanel(
                contentRect: NSRect(x: frame.maxX - size.width - 16, y: frame.minY + 16,
                                    width: size.width, height: size.height),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.hidesOnDeactivate = false
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            panel = window
        }
        panel?.contentView = NSHostingView(rootView:
            Label("\(count) \(count == 1 ? "blocker needs" : "blockers need") your attention",
                  systemImage: "arrow.down.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: size.width, height: size.height)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.secondary.opacity(0.35)))
        )
        panel?.orderFrontRegardless()
    }
}
