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
        let size = NSSize(width: 232, height: 46)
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
        panel?.contentView = NSHostingView(rootView: PillContents(count: count, size: size))
        panel?.orderFrontRegardless()
    }
}

private struct PillContents: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let count: Int
    let size: NSSize

    var body: some View {
        surface
            .padding(4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count == 1 ? "1 blocker needs your attention" : "\(count) blockers need your attention")
    }

    private var contents: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PanelStyle.accent)
            Text(count == 1 ? "1 blocker for you" : "\(count) blockers for you")
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
        .frame(width: size.width - 8, height: size.height - 8)
    }

    @ViewBuilder
    private var surface: some View {
        if reduceTransparency {
            contents.background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                .overlay(Capsule().strokeBorder(.secondary.opacity(0.32)))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                contents.glassEffect(.regular, in: Capsule())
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
