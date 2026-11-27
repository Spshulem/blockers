import AppKit
import SwiftUI

@MainActor
final class BlockerDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppModel.shared.installNotificationActions()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
    }
}

@main
@MainActor
struct BlockerApp: App {
    @NSApplicationDelegateAdaptor(BlockerDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            Dashboard(model: model)
        } label: {
            if let state = model.snapshot {
                Label("↓\(state.incoming.count) ↑\(state.outgoing.count)", systemImage: "link.circle")
                    .labelStyle(.titleAndIcon)
                    .accessibilityLabel("Blocker: \(state.incoming.count) for you, \(state.outgoing.count) waiting on others")
            } else {
                Label("Blocker", systemImage: "link.circle")
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Blocker")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
