import AppKit
import BlockerCore
import SwiftUI

enum DashboardPage: String, CaseIterable, Identifiable {
    case inbox = "Inbox", team = "Team", week = "Week"
    var id: Self { self }

    var icon: String {
        switch self {
        case .inbox: "tray"
        case .team: "person.2"
        case .week: "chart.bar.xaxis"
        }
    }
}

struct BlockerDraft {
    var recipient: UUID?
    var detail = ""
    var source = ""

    var hasContent: Bool { !cleanedDetail.isEmpty || !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func fitsQuickSend(to id: UUID) -> Bool {
        (recipient == nil || recipient == id) && source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var cleanedDetail: String {
        detail.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

@MainActor
final class DashboardPresentation: ObservableObject {
    @Published var page = DashboardPage.inbox
    @Published var showsSettings = false
    @Published var isComposing = false
    @Published var draft = BlockerDraft()
    @Published private(set) var notification: NotificationDestination?
    var opensSource = false

    func compose(state: Snapshot, recipient: UUID? = nil, opensSource: Bool = false) {
        let teammates = state.members.filter { $0.id != state.viewerId }
        guard !teammates.isEmpty else { return }
        if let recipient {
            draft.recipient = recipient
        } else if teammates.count == 1 {
            draft.recipient = teammates.first?.id
        }
        notification = nil
        self.opensSource = opensSource
        showsSettings = false
        isComposing = true
    }

    func showNotification(_ destination: NotificationDestination) {
        page = .inbox
        showsSettings = false
        isComposing = false
        notification = destination.blockerID == nil ? nil : destination
    }

    func closeNotification() { notification = nil }

    func reset() {
        page = .inbox
        showsSettings = false
        isComposing = false
        closeNotification()
        draft = BlockerDraft()
        opensSource = false
    }
}

@MainActor
struct Dashboard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var presentation: DashboardPresentation
    var resize: (NSSize) -> Void = { _ in }

    private var hasSession: Bool { model.credentials != nil }
    private var isHome: Bool {
        !presentation.isComposing && !presentation.showsSettings && presentation.notification == nil
    }

    var panelSize: NSSize {
        let height: CGFloat
        if presentation.showsSettings {
            height = 480
        } else if !hasSession && (model.restoringSession || model.keychainMessage != nil) {
            height = 220
        } else if !hasSession {
            height = model.feedback == nil ? 400 : 448
        } else if presentation.notification != nil {
            height = 332
        } else if presentation.isComposing {
            height = presentation.draft.recipient == nil ? 365 : 426
        } else if model.showsNotificationSetup && isHome {
            height = 433
        } else if presentation.page == .inbox, let snapshot = model.snapshot,
                  snapshot.incoming.isEmpty && snapshot.outgoing.isEmpty {
            height = snapshot.recentResolved.isEmpty ? (snapshot.members.count == 2 ? 294 : 247) : 344
        } else {
            height = 523
        }
        return NSSize(width: 416, height: height)
    }
    private var canCompose: Bool {
        (model.snapshot?.members.count ?? 0) > 1 && model.connectionError == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, PanelStyle.inset)
                .padding(.top, 13)
                .padding(.bottom, 7)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.showsNotificationSetup && hasSession && isHome {
                        notificationSetup
                    }
                    content
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.top, 7)
                    .padding(.bottom, 11)
            }
            if hasSession && isHome { footer }
            if let error = model.connectionError, hasSession {
                PanelNotice(text: error, icon: "wifi.slash")
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.bottom, 8)
            }
            if let feedback = model.feedback {
                PanelNotice(text: feedback.text, icon: feedback.kind == .error ? "exclamationmark.circle" : "checkmark.circle")
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.bottom, 8)
            }
        }
        .padding(.bottom, 6)
        .frame(width: panelSize.width, height: panelSize.height)
        .background(alignment: .top) {
            LinearGradient(colors: [PanelStyle.accent.opacity(0.065), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 158)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .controlSize(.regular)
        .onAppear { resize(panelSize) }
        .onChange(of: panelSize, perform: resize)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.showsNotificationSetup { Task { await model.refreshNotificationStyle() } }
        }
        .onChange(of: model.credentials) { identity in
            if identity == nil { presentation.reset() }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if !isHome {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .blockerToolbarAction()
                .accessibilityLabel("Back")
                .keyboardShortcut(.cancelAction)
            } else {
                BlockerMark()
            }
            Text(model.snapshot?.workspaceName ?? "Blocker")
                .font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 6)
            if isHome {
                if let state = model.snapshot {
                    let viewer = state.name(state.viewerId)
                    Text(viewer).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .layoutPriority(-1)
                }
                Button {
                    model.clearFeedback()
                    presentation.showsSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .blockerToolbarAction()
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
                .keyboardShortcut(",", modifiers: .command)
            }
            if !hasSession && isHome {
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.link)
            }
        }
    }

    private var notificationSetup: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top) {
                Label("Keep alerts on screen", systemImage: "bell.badge")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    model.dismissNotificationSetup()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss notification setup")
                .help("Dismiss")
            }
            Text("In System Settings, allow Blocker notifications and choose Persistent.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Notification Settings…", action: openMacNotificationSettings).buttonStyle(.link)
        }
        .padding(11)
        .background(PanelStyle.accent.opacity(0.07), in: .rect(cornerRadius: PanelStyle.radius))
    }

    private var footer: some View {
        VStack(spacing: 8) {
            quickCapture
            GlassToolbar {
                HStack(spacing: 9) {
                    HStack(spacing: 2) {
                        ForEach(DashboardPage.allCases) { page in
                            let selected = presentation.page == page
                            Button {
                                presentation.page = page
                                model.clearFeedback()
                            } label: {
                                Label(page.rawValue, systemImage: page.icon)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? PanelStyle.accent : Color.primary.opacity(0.78))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .background(selected ? PanelStyle.accent.opacity(0.13) : .clear, in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(4)
                    .blockerGlassBar()
                    if canCompose { composeButton }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Workspace navigation")
        }
        .padding(.horizontal, PanelStyle.inset)
        .padding(.top, 4)
        .padding(.bottom, 7)
    }

    private var composeButton: some View {
        let hasDraft = presentation.draft.hasContent
        return Button(action: { begin() }) {
            Image(systemName: hasDraft ? "square.and.pencil" : "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(PanelStyle.actionFill, in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.19)).allowsHitTesting(false) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("n", modifiers: .command)
        .accessibilityLabel(hasDraft ? "Resume draft" : "New blocker")
        .help(hasDraft ? "Resume draft (⌘N)" : "New blocker (⌘N)")
    }

    @ViewBuilder
    private var content: some View {
        if presentation.showsSettings {
            SettingsView(model: model)
        } else if let state = model.snapshot {
            if let destination = presentation.notification {
                if let item = destination.blocker(in: state) {
                    NotificationBlockerView(model: model, item: item, requester: state.name(item.requesterId))
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        EmptyQueue(icon: "tray", title: "Blocker unavailable",
                                   detail: "It may have been resolved and moved out of your recent history.")
                        Button("Back to inbox", action: back).buttonStyle(.link)
                    }
                }
            } else if presentation.isComposing {
                VStack(alignment: .leading, spacing: 16) {
                    PageTitle(title: "New blocker")
                    ComposerView(model: model, state: state, draft: $presentation.draft,
                                 opensSource: presentation.opensSource, sent: finishSending)
                }
            } else {
                switch presentation.page {
                case .inbox:
                    InboxView(model: model, state: state) { presentation.page = .team }
                case .team:
                    TeamView(model: model, state: state) { begin(recipient: $0) }
                case .week:
                    WeekView(model: model, state: state)
                }
            }
        } else if hasSession {
            if model.connectionError == nil {
                ProgressView("Opening workspace…").controlSize(.small)
            }
        } else if model.restoringSession || model.keychainMessage != nil {
            VStack(alignment: .leading, spacing: 12) {
                PageTitle(title: model.restoringSession ? "Opening Blocker…" : "Unlock your workspace",
                          subtitle: "Allow Blocker to access your saved session if macOS asks.")
                if model.restoringSession {
                    ProgressView().controlSize(.small).accessibilityLabel("Waiting for Keychain")
                } else {
                    Button("Try again") { model.restoreSession() }
                        .blockerPrimaryAction()
                }
            }
        } else {
            WelcomeView(model: model) { created in
                presentation.reset()
                presentation.page = created ? .team : .inbox
            }
        }
    }

    @ViewBuilder
    private var quickCapture: some View {
        if presentation.page == .inbox, isHome,
           let state = model.snapshot, state.members.count == 2,
           let teammate = state.members.first(where: { $0.id != state.viewerId }),
           presentation.draft.fitsQuickSend(to: teammate.id) {
            QuickCapture(model: model, teammate: teammate, draft: $presentation.draft,
                         addSource: { begin(recipient: teammate.id, opensSource: true) }, sent: finishSending)
        }
    }

    private func finishSending() {
        presentation.draft = BlockerDraft()
        presentation.isComposing = false
        presentation.page = .inbox
    }

    private func begin(recipient: UUID? = nil, opensSource: Bool = false) {
        guard canCompose, let state = model.snapshot else { return }
        model.clearFeedback()
        presentation.compose(state: state, recipient: recipient, opensSource: opensSource)
    }

    private func back() {
        guard !model.busy else { return }
        model.clearFeedback()
        presentation.isComposing = false
        presentation.showsSettings = false
        presentation.closeNotification()
    }
}

@MainActor
private struct WelcomeView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case join = "Join a team", create = "Host a team"
        var id: Self { self }
    }

    enum Field: Hashable { case name, workspace, code }

    @ObservedObject var model: AppModel
    let connected: (Bool) -> Void

    @State private var mode = Mode.join
    @State private var name = ""
    @State private var workspace = ""
    @State private var code = ""
    @State private var server = API.defaultBase
    @State private var showsConnection = false
    @FocusState private var focused: Field?

    private var creating: Bool { mode == .create }
    private var invite: WorkspaceInvite? { WorkspaceInvite(text: code) }
    private var canSubmit: Bool {
        !model.busy && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (creating ? !workspace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : invite != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(title: "Welcome to Blocker", subtitle: "Send a request. Know when your teammate sees it.")
            Picker("Workspace setup", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.busy)
            .onChange(of: mode) { _ in
                focused = creating ? .name : .code
                model.clearFeedback()
            }

            VStack(alignment: .leading, spacing: 8) {
                if !creating {
                    field("Invite code", hint: "Paste the full code", value: $code, field: .code)
                }
                field("Your name", hint: "e.g. Alex Chen", value: $name, field: .name)
                if creating {
                    field("Workspace name", hint: "e.g. Design team", value: $workspace, field: .workspace)
                }
            }
            .disabled(model.busy)
            .onSubmit {
                switch focused {
                case .code: if invite != nil { focused = .name }
                case .name where creating: focused = .workspace
                default: submit()
                }
            }
            .task {
                await Task.yield()
                focused = creating ? .name : .code
            }

            attentionDefaults

            HStack(alignment: .center, spacing: 10) {
                Label(connectionHint, systemImage: creating ? "macwindow" : "network")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if model.busy {
                    ProgressView().controlSize(.small).accessibilityLabel("Connecting to workspace")
                }
                Button(action: submit) {
                    Label(creating ? "Create workspace" : "Join workspace", systemImage: "arrow.right")
                }
                .blockerPrimaryAction()
                .disabled(!canSubmit)
            }
            if !model.includesHost && invite?.serverURL == nil {
                DisclosureGroup("Advanced connection", isExpanded: $showsConnection) {
                    TextField("Server URL", text: $server)
                        .textFieldStyle(.roundedBorder)
                        .padding(.top, 4)
                }
                .font(.caption)
                .disabled(model.busy)
            }
        }
    }

    private var attentionDefaults: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "bell.badge").foregroundStyle(PanelStyle.accent).frame(width: 17)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Persistent alerts").font(.caption.weight(.semibold))
                    Text("Choose Allow when macOS asks.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Image(systemName: "pin").foregroundStyle(PanelStyle.accent).frame(width: 17)
                    .accessibilityHidden(true)
                Text("Desktop reminder").font(.caption.weight(.semibold))
                Spacer()
                Toggle("Desktop reminder", isOn: $model.showPill)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: PanelStyle.radius))
    }

    private func field(_ title: String, hint: String, value: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).accessibilityHidden(true)
            TextField(title, text: value, prompt: Text(hint))
                .textFieldStyle(.roundedBorder)
                .focused($focused, equals: field)
        }
    }

    private var connectionHint: String {
        if creating { return "This Mac hosts the workspace." }
        if invite?.localAddress != nil { return "Connect to the same Wi-Fi or Ethernet network." }
        if invite?.tailnetHost != nil { return "Connect to your teammate’s Tailscale network." }
        if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Paste the full invite code." }
        return "Get an invite from your teammate."
    }

    private func submit() {
        guard canSubmit else { return }
        let create = creating
        Task {
            await model.onboard(server: server, workspace: workspace, name: name, code: code, creating: create)
            if model.credentials != nil { connected(create) }
        }
    }
}

@MainActor
private struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var forgetConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            PageTitle(title: "Settings")
            UpdateSettings()
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    settingsIcon("bell.badge")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Mac notifications").font(.subheadline.weight(.semibold))
                            Spacer(minLength: 4)
                            if let style = model.notificationStyle {
                                Text(style.label).font(.caption2.weight(.medium))
                                    .foregroundStyle(style == .persistent ? PanelStyle.accent : .secondary)
                                    .padding(.horizontal, 7).padding(.vertical, 4)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                        Text(model.notificationStyle == .persistent
                             ? "Alerts stay visible until dismissed or handled."
                             : "Choose Persistent in System Settings to keep alerts on screen.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 10) {
                    if model.notificationStyle == .notRequested {
                        Button("Allow notifications") { Task { await model.enableNotifications() } }
                            .buttonStyle(.bordered)
                            .disabled(model.requestingNotificationPermission)
                    }
                    Button("Open System Settings", action: openMacNotificationSettings)
                        .buttonStyle(.link)
                }
                .padding(.leading, 34)
                if model.notificationStyle == .off, let message = model.notificationMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(11)
            .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: PanelStyle.radius))

            HStack(alignment: .top, spacing: 10) {
                settingsIcon("pin")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Desktop reminder").font(.subheadline.weight(.semibold))
                    Text("Keeps a small glass pill visible until you’ve replied.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("Desktop reminder", isOn: $model.showPill)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .padding(11)
            .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: PanelStyle.radius))

            VStack(alignment: .leading, spacing: 8) {
                SectionHeading("Quiet hours", symbol: "moon")
                HStack {
                    hourPicker("From", hour: $model.quietStart)
                    hourPicker("Until", hour: $model.quietEnd)
                }
                Text(model.quietStart == model.quietEnd
                     ? "Quiet hours are off."
                     : "Pauses hourly summaries in this Mac’s time zone. New blockers and pokes may still alert.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = model.keychainMessage { PanelNotice(text: message, icon: "key") }
            HStack {
                Button("Quit Blocker") { NSApp.terminate(nil) }
                Spacer()
                if model.credentials != nil {
                    Button("Forget this device…", role: .destructive) { forgetConfirmation = true }
                        .disabled(model.busy)
                        .confirmationDialog("Forget this identity?", isPresented: $forgetConfirmation, titleVisibility: .visible) {
                            Button("Forget this device", role: .destructive) { model.forget() }
                        } message: {
                            Text("This removes the local session. You won’t be able to recover the same identity. The workspace and its requests stay on the server.")
                        }
                }
            }
            .buttonStyle(.bordered)
        }
        .task { await model.refreshNotificationStyle() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshNotificationStyle() }
        }
    }

    private func settingsIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PanelStyle.accent)
            .frame(width: 24, height: 24)
            .background(PanelStyle.accent.opacity(0.10), in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }

    private func hourPicker(_ label: String, hour: Binding<Int>) -> some View {
        Picker(label, selection: hour) {
            ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
        .fixedSize()
    }
}

@MainActor
private func openMacNotificationSettings() {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
    NSWorkspace.shared.open(url)
}

@MainActor
private struct UpdateSettings: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading("Updates", symbol: "arrow.down.circle")
            Text(updates.buildLabel)
                .font(.caption).foregroundStyle(.secondary)
            if updates.isAvailable {
                Toggle("Check automatically", isOn: Binding(
                    get: { updates.checksAutomatically }, set: { updates.setAutomaticChecks($0) }
                ))
                Toggle("Install automatically", isOn: Binding(
                    get: { updates.installsAutomatically }, set: { updates.setAutomaticInstalls($0) }
                ))
                .disabled(!updates.checksAutomatically)
            } else {
                Text(updates.localResult ?? "Check GitHub for source changes. Local builds update by rebuilding.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Check for Updates…", action: updates.checkNow)
                    .buttonStyle(.bordered)
                    .disabled(!updates.canCheck)
                if !updates.isAvailable {
                    Link("Update instructions", destination: AppUpdates.instructionsURL)
                    Link("Releases", destination: AppUpdates.releasesURL)
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: PanelStyle.radius))
    }
}
