import AppKit
import BlockerCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var credentials: Credentials?
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var inviteCode: String?
    @Published private(set) var busy = false
    @Published private(set) var reportLoading = false
    @Published private(set) var connectionError: String?
    @Published private(set) var actionMessage: String?
    @Published private(set) var notificationMessage: String?
    @Published private(set) var keychainMessage: String?
    @Published var showPill: Bool {
        didSet {
            defaults.set(showPill, forKey: "showPill")
            updatePill()
        }
    }
    @Published var quietStart: Int { didSet { defaults.set(quietStart, forKey: "quietStart") } }
    @Published var quietEnd: Int { didSet { defaults.set(quietEnd, forKey: "quietEnd") } }

    private let defaults = UserDefaults.standard
    private let pill = AttentionPill()
    private var syncTask: Task<Void, Never>?
    private var alerts = AlertLedger()
    private lazy var notifications = Notifications { [weak self] id, workspace in
        await self?.acknowledgeFromNotification(id, workspace: workspace)
    }

    private init() {
        let defaults = UserDefaults.standard
        showPill = defaults.bool(forKey: "showPill")
        quietStart = defaults.object(forKey: "quietStart") as? Int ?? 18
        quietEnd = defaults.object(forKey: "quietEnd") as? Int ?? 8
        do {
            credentials = try Credentials.load()
        } catch {
            keychainMessage = "Blocker could not read its session from Keychain."
        }
    }

    func installNotificationActions() { notifications.install() }

    func start() {
        guard let session = credentials else { return }
        syncTask?.cancel()
        let ledgerKey = "alerts.\(session.userId.uuidString)"
        alerts = defaults.data(forKey: ledgerKey)
            .flatMap { try? JSONDecoder().decode(AlertLedger.self, from: $0) } ?? AlertLedger()
        syncTask = Task { await synchronize(session, ledgerKey: ledgerKey) }
    }

    func onboard(server: String, workspace: String, name: String, code: String, creating: Bool) async {
        guard !busy, credentials == nil else { return }
        busy = true
        actionMessage = nil
        defer { busy = false }
        do {
            let api = try API(base: server)
            let zone = TimeZone.current.identifier
            let workspaceZone = TimeZone.knownTimeZoneIdentifiers.contains(zone) ? zone : "UTC"
            let result = creating
                ? try await api.create(workspace: workspace, name: name, timeZone: workspaceZone)
                : try await api.join(name: name, code: code)
            let session = Credentials(server: server, token: result.token,
                                      workspaceId: result.workspaceId, userId: result.userId)
            do {
                try session.save()
                keychainMessage = nil
            } catch {
                keychainMessage = "Keychain could not save this session. It will be lost when Blocker quits."
            }
            credentials = session
            inviteCode = result.inviteCode
            await enableNotifications()
            start()
        } catch {
            actionMessage = display(error)
        }
    }

    func forget() {
        guard let session = credentials, !busy else { return }
        do {
            try Credentials.forget()
        } catch {
            actionMessage = "Blocker could not remove this session from Keychain."
            return
        }
        syncTask?.cancel()
        syncTask = nil
        defaults.removeObject(forKey: "alerts.\(session.userId.uuidString)")
        alerts = AlertLedger()
        credentials = nil
        snapshot = nil
        report = nil
        reportLoading = false
        inviteCode = nil
        connectionError = nil
        actionMessage = nil
        keychainMessage = nil
        notifications.clearAll()
        updatePill()
    }

    func enableNotifications() async { notificationMessage = await notifications.requestPermission() }

    func send(to recipient: UUID, description: String, url: String) async -> Bool {
        await perform(success: "Blocker sent.") { api in
            _ = try await api.send(to: recipient, description: description, url: url.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func act(_ action: BlockerAction, on id: UUID) async {
        let messages: [BlockerAction: String] = [
            .acknowledge: "Acknowledged.", .resolve: "Resolved.", .poke: "Poke sent."
        ]
        let ok = await perform(success: messages[action] ?? "") { api in try await api.act(action, on: id) }
        if ok && action == .acknowledge { notifications.clear(id) }
    }

    func rotateInvite() async {
        _ = await perform(success: "New pairing code created.") { api in
            inviteCode = try await api.rotateInvite().code
        }
    }

    func revokeInvite() async {
        _ = await perform(success: "Pairing code revoked.") { api in
            try await api.revokeInvite()
            inviteCode = nil
        }
    }

    func loadReport() async {
        guard let session = credentials, !reportLoading else { return }
        reportLoading = true
        do {
            let result = try await session.api.report()
            if credentials == session { report = result }
        } catch {
            if credentials == session && !Task.isCancelled { actionMessage = display(error) }
        }
        if credentials == session { reportLoading = false }
    }

    private func perform(success: String, request: (API) async throws -> Void) async -> Bool {
        guard let session = credentials, !busy else { return false }
        busy = true
        actionMessage = nil
        defer { busy = false }
        do {
            try await request(session.api)
            actionMessage = success
            return true
        } catch {
            actionMessage = display(error)
            return false
        }
    }

    private func acknowledgeFromNotification(_ id: UUID, workspace: UUID) async {
        guard let session = credentials, session.workspaceId == workspace else { return }
        do {
            try await session.api.act(.acknowledge, on: id)
            if credentials == session {
                actionMessage = "Acknowledged from notification."
                notifications.clear(id)
            }
        } catch {
            if credentials == session {
                actionMessage = "Could not acknowledge from notification: " + display(error)
            }
        }
    }

    private func synchronize(_ session: Credentials, ledgerKey: String) async {
        var delay = 2
        while !Task.isCancelled && credentials == session {
            do {
                let result = try await session.api.snapshot()
                guard !Task.isCancelled, credentials == session else { return }
                guard result.viewerId == session.userId, result.workspaceId == session.workspaceId else {
                    connectionError = "The server returned a different identity."
                    updatePill()
                    return
                }
                let incoming = result.incoming
                let byID = Dictionary(uniqueKeysWithValues: incoming.map { ($0.id, $0) })
                for id in alerts.trackedIDs where byID[id] == nil { notifications.clear(id) }
                for item in snapshot?.incoming ?? [] where item.acknowledgedAt == nil && byID[item.id]?.acknowledgedAt != nil {
                    notifications.clear(item.id)
                }
                if incoming.isEmpty && (snapshot == nil || snapshot?.incoming.isEmpty == false) {
                    notifications.clearHourly()
                }
                snapshot = result
                connectionError = nil
                updatePill()
                let previousAlerts = alerts
                let signals = alerts.consume(
                    incoming, now: Date(), workZone: TimeZone(identifier: result.timeZone) ?? .gmt,
                    quietZone: .autoupdatingCurrent, quiet: QuietHours(start: quietStart, end: quietEnd)
                )
                if alerts != previousAlerts, let data = try? JSONEncoder().encode(alerts) {
                    defaults.set(data, forKey: ledgerKey)
                }
                if !signals.isEmpty {
                    let delivered = await notifications.deliver(signals, snapshot: result)
                    guard !Task.isCancelled, credentials == session else { return }
                    if !delivered { notificationMessage = "Check Blocker’s notification permission in System Settings." }
                }
                delay = 2
            } catch {
                guard !Task.isCancelled, credentials == session else { return }
                if let error = error as? APIError, error.status == 401 {
                    connectionError = "This server no longer recognizes this identity. Use Forget this device to start again."
                    updatePill()
                    return
                }
                connectionError = "Sync paused. " + display(error)
                updatePill()
                delay = min(60, max(delay * 2, (error as? APIError)?.retryAfter ?? 0))
            }
            do {
                try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            } catch {
                return
            }
        }
    }

    private func updatePill() {
        pill.update(count: showPill && connectionError == nil ? snapshot?.incoming.count ?? 0 : 0)
    }

    private func display(_ error: Error) -> String {
        if let error = error as? APIError, let seconds = error.retryAfter {
            return "\(error.message) Try again in \(seconds)s."
        }
        return error.localizedDescription
    }
}
