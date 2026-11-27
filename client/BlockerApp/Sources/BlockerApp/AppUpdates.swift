import Combine
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()

    @Published private(set) var canCheck = false
    @Published private(set) var checksAutomatically = false
    @Published private(set) var installsAutomatically = false
    private(set) var isAvailable = false

    #if canImport(Sparkle)
    private var controller: SPUStandardUpdaterController?
    #endif

    private init() {
        #if canImport(Sparkle)
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        isAvailable = true
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$checksAutomatically)
        updater.publisher(for: \.automaticallyDownloadsUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$installsAutomatically)
        #endif
    }

    func checkNow() {
        #if canImport(Sparkle)
        guard canCheck else { return }
        controller?.checkForUpdates(nil)
        #endif
    }

    func setAutomaticChecks(_ enabled: Bool) {
        #if canImport(Sparkle)
        controller?.updater.automaticallyChecksForUpdates = enabled
        #endif
    }

    func setAutomaticInstalls(_ enabled: Bool) {
        #if canImport(Sparkle)
        controller?.updater.automaticallyDownloadsUpdates = enabled
        #endif
    }
}
