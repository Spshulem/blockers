import AppKit
import Sparkle

@MainActor
final class UpdateProbe: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?
    private let action = ProcessInfo.processInfo.environment["BLOCKER_PROBE_ACTION"] ?? "find"

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "2" {
            exit(0)
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        if action == "install" {
            guard controller.updater.automaticallyChecksForUpdates,
                  controller.updater.automaticallyDownloadsUpdates else { exit(2) }
            controller.updater.checkForUpdatesInBackground()
        } else {
            controller.updater.checkForUpdateInformation()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            fputs("Updater did not finish in 30 seconds.\n", stderr)
            exit(1)
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        guard item.versionString == "2", action != "reject" else { exit(1) }
        print("Sparkle found the signed build 2.")
        if action == "find" { exit(0) }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard let error else { return }
        let detail = (error as NSError)
        if action == "reject", detail.domain == "SUSparkleErrorDomain",
           detail.localizedDescription.localizedCaseInsensitiveContains("sign") {
            print("Sparkle refused the tampered feed: \(detail.localizedDescription)")
            exit(0)
        }
        fputs("Sparkle update failed (\(detail.domain) \(detail.code)): \(detail.localizedDescription)\n", stderr)
        exit(1)
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        DispatchQueue.main.async { install() }
        return true
    }
}

@main
enum UpdateProbeApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = UpdateProbe()
        application.delegate = delegate
        application.run()
        withExtendedLifetime(delegate) {}
    }
}
