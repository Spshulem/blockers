import AppKit
import BlockerCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(restoringSession: true) { nil }

    @Published private(set) var credentials: Credentials?
    @Published private(set) var restoringSession: Bool
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var inviteCode: String?
    @Published private(set) var busy = false
    @Published private(set) var reportLoading = false
    @Published private(set) var connectionError: String?
    struct Feedback: Equatable {
        enum Kind { case success, error }
        let kind: Kind
        let text: String
    }

    @Published private(set) var feedback: Feedback?
    @Published private(set) var notificationMessage: String?
    @Published private(set) var notificationStyle: DesktopNotificationStyle?
    @Published private(set) var showsNotificationSetup = false
    @Published private(set) var openedNotification: NotificationDestination?
    @Published private(set) var keychainMessage: String?
    @Published var showPill: Bool {
        didSet {
            defaults.set(showPill, forKey: "showPill")
            updatePill()
        }
    }
    @Published var quietStart: Int { didSet { defaults.set(quietStart, forKey: "quietStart") } }
    @Published var quietEnd: Int { didSet { defaults.set(quietEnd, forKey: "quietEnd") } }

    private let localHost = LocalHost()
    var includesHost: Bool { localHost.included }

    private let defaults: UserDefaults
    private let pill = AttentionPill()
    private var restorationTask: Task<Void, Never>?
    private var pendingDestination: NotificationDestination?
    private var syncTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var snapshotVersion = 0
    @Published private(set) var requestingNotificationPermission = false
    private var alerts = AlertLedger()
    private lazy var notifications = Notifications(
        acknowledge: { [weak self] destination in await self?.acknowledgeFromNotification(destination) },
        open: { [weak self] destination in self?.openFromNotification(destination) }
    )

    init(defaults: UserDefaults = .standard, restoringSession: Bool = false,
         loadSession: () throws -> Credentials?) {
        self.defaults = defaults
        self.restoringSession = restoringSession
        showPill = defaults.object(forKey: "showPill") as? Bool ?? true
        quietStart = defaults.object(forKey: "quietStart") as? Int ?? 18
        quietEnd = defaults.object(forKey: "quietEnd") as? Int ?? 8
        do {
            credentials = try loadSession()
        } catch {
            keychainMessage = "Blocker could not read its session from Keychain."
        }
    }

    func stopHosting() { localHost.stop() }

    func installNotificationActions() { notifications.install() }

    func restoreSession() {
        guard credentials == nil, restorationTask == nil else { return }
        restoringSession = true
        keychainMessage = nil
        restorationTask = Task {
            // macOS can wait for the user to approve a local build’s Keychain access.
            let result = await Task.detached(priority: .userInitiated) { Result { try Credentials.load() } }.value
            switch result {
            case .success(let saved):
                credentials = saved
            case .failure:
                keychainMessage = "Blocker needs access to your saved session in Keychain."
            }
            restoringSession = false
            restorationTask = nil
            if credentials != nil {
                start()
                if let pendingDestination { openFromNotification(pendingDestination) }
            }
            pendingDestination = nil
        }
    }

    func start() {
        guard let session = credentials else { return }
        syncTask?.cancel()
        let ledgerKey = "alerts.\(session.userId.uuidString)"
        alerts = defaults.data(forKey: ledgerKey)
            .flatMap { try? JSONDecoder().decode(AlertLedger.self, from: $0) } ?? AlertLedger()
        syncTask = Task { await synchronize(session, ledgerKey: ledgerKey) }
    }

    func stopSync() {
        syncTask?.cancel()
        syncTask = nil
    }

    func onboard(server: String, workspace: String, name: String, code: String, creating: Bool) async {
        guard !busy, credentials == nil, !restoringSession, keychainMessage == nil else { return }
        busy = true
        clearFeedback()
        defer { busy = false }
        do {
            let invite = creating ? nil : WorkspaceInvite(text: code)
            if !creating && invite == nil {
                showFeedback(.error, "Paste the complete workspace invite code.")
                return
            }
            let endpoint = invite?.serverURL ?? server
            if creating && endpoint == API.defaultBase && includesHost {
                guard await localHost.start() else {
                    showFeedback(.error, "Couldn’t start this Mac’s workspace. Quit and reopen Blocker, then try again.")
                    return
                }
            }
            let api = try API(base: endpoint, fingerprint: invite?.fingerprint)
            let zone = TimeZone.current.identifier
            let workspaceZone = TimeZone.knownTimeZoneIdentifiers.contains(zone) ? zone : "UTC"
            let result = creating
                ? try await api.create(workspace: workspace, name: name, timeZone: workspaceZone)
                : try await api.join(name: name, code: invite?.code ?? "")
            let session = Credentials(server: endpoint, token: result.token,
                                      workspaceId: result.workspaceId, userId: result.userId,
                                      fingerprint: invite?.fingerprint)
            do {
                try session.save()
                keychainMessage = nil
            } catch {
                keychainMessage = "Keychain could not save this session. It will be lost when Blocker quits."
            }
            credentials = session
            inviteCode = result.inviteCode
            requestingNotificationPermission = true
            start()
            Task { await finishNotificationPermissionRequest(onboarding: true) }
        } catch {
            let invite = creating ? nil : WorkspaceInvite(text: code)
            if invite?.localAddress != nil, let failure = error as? URLError {
                switch failure.code {
                case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
                     .serverCertificateNotYetValid, .secureConnectionFailed, .cancelled:
                    showFeedback(.error, "Couldn’t verify the host. Ask your teammate to copy a fresh invite.")
                default:
                    showFeedback(.error, "Can’t reach the host. Join the same network, allow Local Network access for Blocker, and check that the host Mac is awake.")
                }
            } else if invite?.tailnetHost != nil, error is URLError {
                showFeedback(.error, "Can’t reach the host. Check that Tailscale is connected and the host Mac is awake.")
            } else {
                showFeedback(.error, display(error))
            }
        }
    }

    func forget() {
        guard let session = credentials, !busy else { return }
        do {
            try Credentials.forget()
        } catch {
            showFeedback(.error, "Blocker could not remove this session from Keychain.")
            return
        }
        stopSync()
        defaults.removeObject(forKey: "alerts.\(session.userId.uuidString)")
        alerts = AlertLedger()
        credentials = nil
        snapshot = nil
        openedNotification = nil
        showsNotificationSetup = false
        report = nil
        reportLoading = false
        inviteCode = nil
        connectionError = nil
        clearFeedback()
        keychainMessage = nil
        notifications.clearAll()
        updatePill()
    }

    func enableNotifications() async {
        guard !requestingNotificationPermission else { return }
        requestingNotificationPermission = true
        await finishNotificationPermissionRequest()
    }

    private func finishNotificationPermissionRequest(onboarding: Bool = false) async {
        notificationMessage = await notifications.requestPermission()
        await refreshNotificationStyle()
        requestingNotificationPermission = false
        if onboarding, credentials != nil, let style = notificationStyle {
            showsNotificationSetup = [.off, .centerOnly, .temporary].contains(style)
        }
    }

    func dismissNotificationSetup() { showsNotificationSetup = false }

    func refreshNotificationStyle() async {
        let style = await notifications.presentationStyle()
        if notificationStyle != style { notificationStyle = style }
        if style == .persistent { dismissNotificationSetup() }
    }

    func send(to recipient: UUID, description: String, url: String) async -> Bool {
        await perform(success: "Blocker sent.") { api in
            let item = try await api.send(to: recipient, description: description, url: url.trimmingCharacters(in: .whitespacesAndNewlines))
            apply(item)
        }
    }

    func act(_ action: BlockerAction, on id: UUID) async {
        let messages: [BlockerAction: String] = [
            .acknowledge: "Acknowledged.", .resolve: "Resolved.", .poke: "Poke sent."
        ]
        let ok = await perform(success: messages[action] ?? "") { api in
            let item = try await api.act(action, on: id)
            apply(item)
        }
        if ok && action == .acknowledge { notifications.clear(id) }
    }

    func copyInvite(usingLocalNetwork: Bool = false) {
        guard let code = inviteCode, let expiry = snapshot?.inviteExpiresAt, expiry > Date() else { return }
        let tailnet = usingLocalNetwork ? nil : snapshot?.tailnetHost
        let local = tailnet == nil ? snapshot?.localShare?.address : nil
        guard !usingLocalNetwork || local != nil,
              let invite = WorkspaceInvite(code: code, tailnetHost: tailnet, localAddress: local) else { return }
        if copyToPasteboard(invite.text) { showFeedback(.success, "Invite code copied.") }
    }

    func shareAndCopyInvite() async {
        if snapshot?.localShare?.address == nil, !(await setLocalSharing(true)) { return }
        if inviteCode != nil, let expiry = snapshot?.inviteExpiresAt, expiry > Date() {
            copyInvite(usingLocalNetwork: true)
        } else {
            await rotateAndCopyInvite(usingLocalNetwork: true)
        }
    }

    @discardableResult
    func setLocalSharing(_ enabled: Bool) async -> Bool {
        await perform(success: enabled ? "Local sharing is on." : "Local sharing is off.") { api in
            let sharing = try await api.setLocalSharing(enabled)
            snapshotVersion += 1
            snapshot?.localShare = sharing
        }
    }

    func rotateAndCopyInvite(usingLocalNetwork: Bool = false) async {
        let ok = await perform(success: "New invite code created.") { api in
            let invite = try await api.rotateInvite()
            snapshotVersion += 1
            inviteCode = invite.code
            snapshot?.updateInvite(expiry: invite.expiresAt)
        }
        if ok { copyInvite(usingLocalNetwork: usingLocalNetwork) }
    }

    private func copyToPasteboard(_ code: String) -> Bool {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(code, forType: .string) { return true }
        showFeedback(.error, "Couldn’t copy the code. Select the code to copy it.")
        return false
    }

    func revokeInvite() async {
        _ = await perform(success: "Pairing code revoked.") { api in
            try await api.revokeInvite()
            snapshotVersion += 1
            inviteCode = nil
            snapshot?.updateInvite(expiry: nil)
        }
    }

    func loadReport() async {
        guard let session = credentials, !reportLoading else { return }
        reportLoading = true
        do {
            let result = try await session.api.report()
            if credentials == session { report = result }
        } catch {
            if credentials == session && !Task.isCancelled { showFeedback(.error, display(error)) }
        }
        if credentials == session { reportLoading = false }
    }

    private func perform(success: String, request: (API) async throws -> Void) async -> Bool {
        guard let session = credentials, !busy else { return false }
        busy = true
        clearFeedback()
        defer { busy = false }
        do {
            try await request(session.api)
            showFeedback(.success, success)
            return true
        } catch {
            showFeedback(.error, display(error))
            return false
        }
    }

    private func openFromNotification(_ destination: NotificationDestination) {
        if restoringSession {
            pendingDestination = destination
            return
        }
        guard let session = credentials,
              destination.belongsTo(workspaceID: session.workspaceId, userID: session.userId) else { return }
        clearFeedback()
        openedNotification = destination
    }

    private func acknowledgeFromNotification(_ destination: NotificationDestination) async {
        if restoringSession {
            restoreSession()
            await restorationTask?.value
        }
        guard let session = credentials, let id = destination.blockerID,
              destination.belongsTo(workspaceID: session.workspaceId, userID: session.userId) else { return }
        do {
            let item = try await session.api.act(.acknowledge, on: id)
            if credentials == session {
                apply(item)
                showFeedback(.success, "Acknowledged from notification.")
                notifications.clear(id)
            }
        } catch {
            if credentials == session {
                showFeedback(.error, "Could not acknowledge from notification: " + display(error))
            }
        }
    }

    func clearFeedback() {
        feedbackTask?.cancel()
        feedback = nil
    }

    private func showFeedback(_ kind: Feedback.Kind, _ text: String) {
        clearFeedback()
        feedback = Feedback(kind: kind, text: text)
        if kind == .success {
            feedbackTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 3_500_000_000) } catch { return }
                self?.feedback = nil
            }
        }
    }

    private func apply(_ item: Blocker) {
        // A poll that started before this write may still contain the previous state.
        snapshotVersion += 1
        snapshot?.apply(item)
        updatePill()
    }

    private func synchronize(_ session: Credentials, ledgerKey: String) async {
        let bundledLocal = session.server == API.defaultBase && includesHost
        if bundledLocal { _ = await localHost.start() }
        let api: API
        do {
            api = try session.api
        } catch {
            connectionError = display(error)
            return
        }
        var delay = 2
        while !Task.isCancelled && credentials == session {
            let version = snapshotVersion
            do {
                let result = try await api.snapshot()
                guard !Task.isCancelled, credentials == session else { return }
                guard version == snapshotVersion else { continue }
                guard result.viewerId == session.userId, result.workspaceId == session.workspaceId else {
                    connectionError = "The server returned a different identity."
                    updatePill()
                    return
                }
                let incoming = result.incoming
                let changed = snapshot != result
                let reconnected = connectionError != nil
                if changed {
                    let byID = Dictionary(uniqueKeysWithValues: incoming.map { ($0.id, $0) })
                    for id in alerts.trackedIDs where byID[id] == nil { notifications.clear(id) }
                    for item in snapshot?.incoming ?? [] where item.acknowledgedAt == nil && byID[item.id]?.acknowledgedAt != nil {
                        notifications.clear(item.id)
                    }
                    if incoming.isEmpty && (snapshot == nil || snapshot?.incoming.isEmpty == false) {
                        notifications.clearHourly()
                    }
                    snapshot = result
                }
                if reconnected { connectionError = nil }
                if changed || reconnected { updatePill() }
                if !requestingNotificationPermission {
                    await deliverAlerts(incoming, in: result, ledgerKey: ledgerKey)
                }
                delay = 2
            } catch {
                guard !Task.isCancelled, credentials == session else { return }
                guard version == snapshotVersion else { continue }
                if let error = error as? APIError, error.status == 401 {
                    connectionError = "This server no longer recognizes this identity. Use Forget this device to start again."
                    updatePill()
                    return
                }
                let message = "Sync paused. " + display(error)
                if connectionError != message {
                    connectionError = message
                    updatePill()
                }
                if bundledLocal && error is URLError { _ = await localHost.start() }
                delay = min(60, max(delay * 2, (error as? APIError)?.retryAfter ?? 0))
            }
            do {
                try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            } catch {
                return
            }
        }
    }

    private func deliverAlerts(_ incoming: [Blocker], in result: Snapshot, ledgerKey: String) async {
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
            if !Task.isCancelled && !delivered {
                notificationMessage = "Check Blocker’s notification permission in System Settings."
            }
        }
    }

    private func updatePill() {
        let summary = showPill
            ? snapshot.flatMap { AttentionSummary(snapshot: $0, isOffline: connectionError != nil) }
            : nil
        pill.update(summary) { [weak self] destination in self?.openFromNotification(destination) }
    }

    private func display(_ error: Error) -> String {
        if let error = error as? APIError, let seconds = error.retryAfter {
            return "\(error.message) Try again in \(seconds)s."
        }
        return error.localizedDescription
    }
}
