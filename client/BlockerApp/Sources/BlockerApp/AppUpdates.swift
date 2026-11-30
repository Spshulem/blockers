import Combine
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()

    static let releasesURL = URL(string: "https://github.com/Spshulem/blockers/releases")!
    static let instructionsURL = URL(string: "https://github.com/Spshulem/blockers#update-a-local-build")!
    private static let sourceURL = URL(string: "https://api.github.com/repos/Spshulem/blockers/commits/main")!

    @Published private(set) var canCheck = true
    @Published private(set) var localResult: String?
    @Published private(set) var checksAutomatically = false
    @Published private(set) var installsAutomatically = false
    private(set) var isAvailable = false

    var buildLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = isAvailable ? version : [version, installedRevision.map { String($0.prefix(7)) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return build.isEmpty ? "Local build" : (isAvailable ? build : "Local build · " + build)
    }

    private var installedRevision: String? {
        Bundle.main.object(forInfoDictionaryKey: "BlockerSourceRevision") as? String
    }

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
        guard canCheck else { return }
        #if canImport(Sparkle)
        if let controller {
            controller.checkForUpdates(nil)
            return
        }
        #endif
        canCheck = false
        localResult = "Checking GitHub…"
        Task { await checkSource() }
    }

    private func checkSource() async {
        defer { canCheck = true }
        do {
            var request = URLRequest(url: Self.sourceURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            request.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let revision = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  revision.utf8.count == 40, revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw URLError(.badServerResponse)
            }
            if let installedRevision {
                localResult = revision == installedRevision
                    ? "You’re on the latest source build."
                    : "Source has changed on GitHub. Rebuild to update."
            } else {
                localResult = "Latest source: \(revision.prefix(7)). This build has no recorded revision."
            }
        } catch {
            localResult = "Couldn’t check GitHub. Try again or open Releases."
        }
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
