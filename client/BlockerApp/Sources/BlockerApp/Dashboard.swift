import AppKit
import BlockerCore
import SwiftUI

enum DashboardPage: String, CaseIterable, Identifiable {
    case inbox = "Inbox", team = "Team", week = "Week"
    var id: Self { self }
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
        if !hasSession {
            height = 330
        } else if presentation.notification != nil {
            height = 300
        } else if presentation.showsSettings {
            height = 355
        } else if presentation.isComposing {
            height = presentation.draft.recipient == nil ? 350 : 418
        } else if presentation.page == .inbox, let snapshot = model.snapshot,
                  snapshot.incoming.isEmpty && snapshot.outgoing.isEmpty {
            height = snapshot.recentResolved.isEmpty ? 252 : 300
        } else {
            height = 485
        }
        return NSSize(width: 424, height: height)
    }
    private var canCompose: Bool {
        (model.snapshot?.members.count ?? 0) > 1 && model.connectionError == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, PanelStyle.inset)
                .padding(.top, 14)
                .padding(.bottom, 12)
            if hasSession && isHome {
                navigation
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.bottom, 10)
            }
            Divider()
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(PanelStyle.inset)
            }
            quickCapture
            if let error = model.connectionError, hasSession {
                Divider()
                PanelNotice(text: error, icon: "wifi.slash")
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.top, 8)
            }
            if let feedback = model.feedback {
                PanelNotice(text: feedback.text, icon: feedback.kind == .error ? "exclamationmark.circle" : "checkmark.circle")
                    .padding(.horizontal, PanelStyle.inset)
                    .padding(.vertical, 8)
            } else {
                Spacer(minLength: 8).frame(height: 8)
            }
        }
        .frame(width: panelSize.width, height: panelSize.height)
        .controlSize(.regular)
        .onAppear { resize(panelSize) }
        .onChange(of: panelSize, perform: resize)
        .onChange(of: model.credentials) { identity in
            if identity == nil { presentation.reset() }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            if !isHome {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.callout.weight(.semibold))
                        .frame(width: 21, height: 24)
                }
                .accessibilityLabel("Back")
                .keyboardShortcut(.cancelAction)
            } else {
                BlockerMark()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline.weight(.semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if let state = model.snapshot {
                    Text(state.name(state.viewerId))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("Teammate dependencies")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            if hasSession && isHome {
                GlassToolbar {
                    HStack(spacing: 6) {
                        if let state = model.snapshot, state.isOwner, state.members.count == 1 {
                            if presentation.page != .team {
                                Button {
                                    presentation.page = .team
                                } label: {
                                    Label("Invite", systemImage: "person.badge.plus")
                                }
                                .blockerPrimaryAction()
                                .accessibilityLabel("Invite a teammate")
                            }
                        } else {
                            Button(action: { begin() }) {
                                Label(presentation.draft.hasContent ? "Resume draft" : "New blocker",
                                      systemImage: presentation.draft.hasContent ? "square.and.pencil" : "plus")
                            }
                            .blockerPrimaryAction()
                            .keyboardShortcut("n", modifiers: .command)
                            .help("Open composer (⌘N)")
                            .disabled(!canCompose)
                        }
                        Button {
                            model.clearFeedback()
                            presentation.showsSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color(nsColor: .labelColor))
                                .frame(width: 30, height: 26)
                                .contentShape(Rectangle())
                        }
                        .blockerToolbarAction()
                        .accessibilityLabel("Settings")
                        .help("Settings (⌘,)")
                        .keyboardShortcut(",", modifiers: .command)
                    }
                }
            }
            if !hasSession {
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.link)
            }
        }
    }

    private var title: String {
        if presentation.isComposing { return "New blocker" }
        if presentation.showsSettings { return "Settings" }
        if presentation.notification != nil { return "Blocker details" }
        return model.snapshot?.workspaceName ?? "Blocker"
    }

    private var navigation: some View {
        Picker("Workspace view", selection: $presentation.page) {
            ForEach(DashboardPage.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .onChange(of: presentation.page) { _ in model.clearFeedback() }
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
                ComposerView(model: model, state: state, draft: $presentation.draft,
                             opensSource: presentation.opensSource, sent: finishSending)
            } else {
                switch presentation.page {
                case .inbox:
                    InboxView(model: model, state: state)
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
            Divider()
            QuickCapture(model: model, teammate: teammate, draft: $presentation.draft,
                         addSource: { begin(recipient: teammate.id, opensSource: true) }, sent: finishSending)
                .padding(.horizontal, PanelStyle.inset)
                .padding(.top, 8)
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
        case create = "Create", join = "Join"
        var id: Self { self }
    }
    enum Field: Hashable { case name, workspace, code }

    @ObservedObject var model: AppModel
    let connected: (Bool) -> Void

    @State private var mode = Mode.create
    @State private var name = ""
    @State private var workspace = ""
    @State private var code = ""
    @State private var server = API.defaultBase
    @State private var showsConnection = false
    @FocusState private var focused: Field?

    private var creating: Bool { mode == .create }
    private var canSubmit: Bool {
        !model.busy && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !(creating ? workspace : code).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Workspace setup", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _ in
                focused = .name
                model.clearFeedback()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(creating ? "Create a workspace" : "Join your team").font(.title3.weight(.semibold))
                Text(creating ? "Give your team one place to see what’s holding up work." : "Paste the invite code your workspace owner shared.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("Display name", text: $name).focused($focused, equals: .name)
                if creating {
                    TextField("Workspace name", text: $workspace).focused($focused, equals: .workspace)
                } else {
                    TextField("Invite code", text: $code).focused($focused, equals: .code)
                }
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                if focused == .name { focused = creating ? .workspace : .code }
                else { submit() }
            }
            .task {
                await Task.yield()
                focused = .name
            }

            HStack {
                DisclosureGroup("Server connection", isExpanded: $showsConnection) {
                    TextField("Server URL", text: $server)
                        .textFieldStyle(.roundedBorder)
                        .padding(.top, 4)
                }
                .font(.caption)
                Button(action: submit) {
                    Label(creating ? "Create workspace" : "Join workspace", systemImage: "arrow.right")
                }
                .blockerPrimaryAction()
                .disabled(!canSubmit)
            }
            if let message = model.keychainMessage {
                PanelNotice(text: message, icon: "key")
            }
        }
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading("Attention")
                Toggle("Show floating attention pill", isOn: $model.showPill)
                    .toggleStyle(.switch)
                Button("Enable notifications") { Task { await model.enableNotifications() } }
                    .buttonStyle(.bordered)
                    .disabled(model.requestingNotificationPermission)
                if let message = model.notificationMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading("Quiet hours")
                HStack {
                    hourPicker("From", hour: $model.quietStart)
                    hourPicker("Until", hour: $model.quietEnd)
                }
                Text(model.quietStart == model.quietEnd
                     ? "Quiet hours are off."
                     : "Pauses hourly summaries in this Mac’s time zone. New blockers and pokes may still alert.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            if let message = model.keychainMessage { PanelNotice(text: message, icon: "key") }
            HStack {
                Button("Quit Blocker") { NSApp.terminate(nil) }
                Spacer()
                Button("Forget this device…", role: .destructive) { forgetConfirmation = true }
                    .disabled(model.busy)
                    .confirmationDialog("Forget this identity?", isPresented: $forgetConfirmation, titleVisibility: .visible) {
                        Button("Forget this device", role: .destructive) { model.forget() }
                    } message: {
                        Text("This removes the local session. You won’t be able to recover the same identity. The workspace and its requests stay on the server.")
                    }
            }
            .buttonStyle(.bordered)
        }
    }

    private func hourPicker(_ label: String, hour: Binding<Int>) -> some View {
        Picker(label, selection: hour) {
            ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
        .fixedSize()
    }
}
