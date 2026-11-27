import AppKit
import BlockerCore
import SwiftUI

@MainActor
final class AttentionPill: NSObject {
    private var panel: NSPanel?
    private var summary: AttentionSummary?
    private var open: ((NotificationDestination) -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func update(_ summary: AttentionSummary?, open: @escaping (NotificationDestination) -> Void) {
        guard self.summary != summary else { return }
        self.summary = summary
        self.open = summary == nil ? nil : open
        if summary == nil {
            panel?.orderOut(nil)
            panel = nil
        } else {
            show()
        }
    }

    @objc private func screenChanged() { show() }

    private func show() {
        guard let summary, let screen = NSScreen.screens.first else { return }
        let size = AttentionPillContents.size
        let frame = screen.visibleFrame
        let bounds = NSRect(x: frame.maxX - size.width - 14, y: frame.minY + 14,
                            width: size.width, height: size.height)
        if panel == nil {
            let window = ReminderPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.hidesOnDeactivate = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.setAccessibilityTitle("Blocker desktop reminder")
            panel = window
        }
        panel?.contentView = NSHostingView(rootView: AttentionPillContents(summary: summary) { [weak self] in
            self?.open?(summary.destination)
        })
        panel?.setFrame(bounds, display: true)
        panel?.orderFrontRegardless()
    }
}

private final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
struct AttentionPillContents: View {
    static let size = CGSize(width: 228, height: 57)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let summary: AttentionSummary
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            surface
        }
        .buttonStyle(.plain)
        .padding(3)
        .accessibilityLabel(summary.count == 1 ? "1 blocker needs your reply" : "\(summary.count) blockers need your reply")
        .accessibilityHint(summary.count == 1 ? "Opens the blocker" : "Opens your inbox")
    }

    private var contents: some View {
        HStack(spacing: 9) {
            BlockerMark(size: 29)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.count == 1 ? "1 blocker needs you" : "\(summary.count) blockers need you")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .monospacedDigit()
                Text(summary.isOffline ? "Waiting to sync" : summary.count == 1 ? "Open blocker" : "Open inbox")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
        .padding(.horizontal, 11)
        .frame(width: Self.size.width - 6, height: Self.size.height - 6)
        .contentShape(Capsule())
    }

    @ViewBuilder
    private var surface: some View {
        if reduceTransparency {
            contents.background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                .overlay(Capsule().strokeBorder(.secondary.opacity(0.32)))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                contents.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                material
            }
            #else
            material
            #endif
        }
    }

    private var material: some View {
        contents.background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.secondary.opacity(0.22)))
    }
}
