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
        model.start()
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
