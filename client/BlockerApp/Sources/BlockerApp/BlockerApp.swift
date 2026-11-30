import AppKit
import SwiftUI

@MainActor
final class BlockerDelegate: NSObject, NSApplicationDelegate {
    private var statusPopover: StatusPopover?

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppModel.shared.installNotificationActions()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        statusPopover = StatusPopover(model: model)
        model.restoreSession()
        _ = AppUpdates.shared
        let defaults = UserDefaults.standard
        if model.includesHost && !defaults.bool(forKey: "hasOpenedWelcome") {
            defaults.set(true, forKey: "hasOpenedWelcome")
            DispatchQueue.main.async { [weak self] in self?.statusPopover?.show() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.stopHosting()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusPopover?.show()
        return false
    }
}

@main
enum BlockerApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = BlockerDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        application.run()
        withExtendedLifetime(delegate) {}
    }
}
