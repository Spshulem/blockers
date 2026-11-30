import BlockerCore
import Foundation

@MainActor
final class LocalHost {
    private var process: Process?
    private var pending: Task<Bool, Never>?
    private static let bundle = Bundle.main
    private static let healthURL = URL(string: API.defaultBase + "/api/health")!

    var included: Bool {
        let runner = Self.bundle.bundleURL.appendingPathComponent("Contents/Helpers/blocker-node")
        return FileManager.default.isExecutableFile(atPath: runner.path)
    }

    func start() async -> Bool {
        if let pending { return await pending.value }
        let task = Task { await launchIfNeeded() }
        pending = task
        let ready = await task.value
        pending = nil
        return ready
    }

    func stop() {
        pending?.cancel()
        if process?.isRunning == true { process?.terminate() }
    }

    private func launchIfNeeded() async -> Bool {
        if await healthy() { return true }
        guard included && !Task.isCancelled else { return false }
        if process?.isRunning != true {
            do {
                let files = FileManager.default
                let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                            appropriateFor: nil, create: true)
                let bundleID = Self.bundle.bundleIdentifier ?? "local.blocker.blocker"
                let directory = support.appendingPathComponent(bundleID == "local.blocker.blocker" ? "Blocker" : bundleID,
                                                              isDirectory: true)
                try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
                let executable = Self.bundle.bundleURL.appendingPathComponent("Contents/Helpers/blocker-node")
                guard let source = Self.bundle.url(forResource: "server", withExtension: "mjs", subdirectory: "BlockerHost") else {
                    return false
                }

                let child = Process()
                child.executableURL = executable
                child.arguments = ["--jitless", source.path]
                child.environment = [
                    "PATH": "/usr/bin:/bin",
                    "BLOCKER_DATA_FILE": directory.appendingPathComponent("data.json").path,
                    "BLOCKER_MANAGED_DIRECTORY": directory.path,
                    "BLOCKER_PARENT_PID": String(ProcessInfo.processInfo.processIdentifier),
                ]
                child.standardInput = FileHandle.nullDevice
                child.standardOutput = FileHandle.nullDevice
                child.standardError = FileHandle.nullDevice
                try child.run()
                process = child
            } catch {
                return false
            }
        }
        for _ in 0..<24 {
            guard !Task.isCancelled else { return false }
            if await healthy() { return true }
            if process?.isRunning != true { break }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return await healthy()
    }

    private func healthy() async -> Bool {
        var request = URLRequest(url: Self.healthURL)
        request.timeoutInterval = 0.4
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return data == Data(#"{"ok":true}"#.utf8)
    }
}
