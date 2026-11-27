import AppKit
import BlockerCore
import Combine
import SwiftUI

@MainActor
final class StatusPopover: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let presentation = DashboardPresentation()
    private var subscriptions = Set<AnyCancellable>()

    init(model: AppModel) {
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        let dashboard = Dashboard(model: model, presentation: presentation) { [weak self] size in
            guard let self, self.popover.contentSize != size else { return }
            self.popover.contentSize = size
        }
        popover.contentSize = dashboard.panelSize
        popover.contentViewController = NSHostingController(rootView: dashboard)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(toggle(_:))
        }

        model.$snapshot.combineLatest(model.$connectionError)
            .sink { [weak self] snapshot, error in self?.updateButton(for: snapshot, offline: error != nil) }
            .store(in: &subscriptions)
        model.$openedNotification
            .compactMap { $0 }
            .sink { [weak self] destination in
                self?.presentation.showNotification(destination)
                self?.show()
            }
            .store(in: &subscriptions)
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            show()
        }
    }

    func show() {
        guard let button = statusItem.button else { return }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        if !popover.isShown {
            popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidShow(_ notification: Notification) {
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        presentation.closeNotification()
    }

    private func updateButton(for snapshot: Snapshot?, offline: Bool) {
        guard let button = statusItem.button else { return }
        let incoming = snapshot?.incoming.count ?? 0
        let outgoing = snapshot?.outgoing.count ?? 0
        let title = [incoming > 0 ? "↓\(incoming)" : nil, outgoing > 0 ? "↑\(outgoing)" : nil]
            .compactMap { $0 }.joined(separator: " ")
        if button.title != title { button.title = title }
        let status = snapshot == nil ? "Blocker" : "Blocker: \(incoming) for you, \(outgoing) waiting on others"
        let description = offline ? status + " · Offline" : status
        button.setAccessibilityLabel(description)
        button.toolTip = description
    }
}
