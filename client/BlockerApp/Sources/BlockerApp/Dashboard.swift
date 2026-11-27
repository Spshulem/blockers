import AppKit
import BlockerCore
import SwiftUI

@MainActor
struct Dashboard: View {
    private enum Page: String, CaseIterable, Identifiable {
        case requests = "Requests", team = "Team", week = "Week", settings = "Settings"
        var id: Self { self }
    }

    @ObservedObject var model: AppModel
    @State private var page = Page.requests
    @State private var creating = true
    @State private var server = API.defaultBase
    @State private var name = ""
    @State private var workspace = ""
    @State private var code = ""
    @State private var composing = false
    @State private var recipient: UUID?
    @State private var description = ""
    @State private var source = ""
    @State private var forgetConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(model.snapshot?.workspaceName ?? "Blocker", systemImage: "link.circle.fill")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if let state = model.snapshot {
                    Text(state.name(state.viewerId)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.link)
            }
            if let error = model.connectionError { notice(error, icon: "wifi.slash") }
            if let message = model.actionMessage { notice(message, icon: "info.circle") }
            if let message = model.keychainMessage { notice(message, icon: "key") }

            if model.credentials == nil {
                onboarding
            } else {
                Picker("View", selection: $page) {
                    ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch page {
                        case .settings:
                            settings
                        case .week:
                            weeklyReport
                                .task { await model.loadReport() }
                        case .requests, .team:
                            if let snapshot = model.snapshot {
                                if page == .requests { requests(snapshot) }
                                else { team(snapshot) }
                            } else if model.connectionError == nil {
                                ProgressView("Connecting…")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                    .padding(.trailing, 6)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 462, height: 535)
        .onChange(of: model.credentials) { identity in
            if identity == nil {
                composing = false
                recipient = nil
                description = ""
                source = ""
                page = .requests
            }
        }
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Know who’s waiting on whom.").font(.title3)
            Picker("Workspace", selection: $creating) {
                Text("Create workspace").tag(true)
                Text("Join workspace").tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            TextField("Your display name", text: $name).accessibilityLabel("Your display name")
            if creating {
                TextField("Workspace name", text: $workspace).accessibilityLabel("Workspace name")
            } else {
                TextField("Pairing code", text: $code).accessibilityLabel("Pairing code")
                Text("Ask the workspace owner for a code. You’ll join as a new member.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Server URL", text: $server).accessibilityLabel("Server URL")
            Button(creating ? "Create workspace" : "Join workspace") {
                Task {
                    await model.onboard(server: server, workspace: workspace, name: name, code: code, creating: creating)
                    if model.credentials != nil {
                        code = ""
                        page = creating ? .settings : .requests
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy || name.trimmingCharacters(in: .whitespaces).isEmpty ||
                      (creating ? workspace.isEmpty : code.isEmpty))
        }
        .textFieldStyle(.roundedBorder)
        .padding(.top, 6)
    }

    @ViewBuilder
    private func requests(_ state: Snapshot) -> some View {
        HStack {
            Text("Your requests").font(.title3.weight(.semibold))
            Spacer()
            Button(composing ? "Cancel" : "New blocker") { composing.toggle() }
                .disabled(state.members.count < 2)
        }
        if state.members.count < 2 {
            Text("Share a pairing code from Settings to add your first teammate.")
                .foregroundStyle(.secondary)
        }
        if composing { composer(state) }

        subheading("For you · \(state.incoming.count)")
        if state.incoming.isEmpty { empty("Nothing waiting on you.") }
        ForEach(state.incoming) { item in
            requestCard(item, heading: "From \(state.name(item.requesterId))") {
                if item.acknowledgedAt == nil {
                    Button("Acknowledge") { Task { await model.act(.acknowledge, on: item.id) } }
                        .disabled(model.busy || model.connectionError != nil)
                }
            }
        }
        subheading("Waiting on others · \(state.outgoing.count)")
        if state.outgoing.isEmpty { empty("You aren’t waiting on anyone.") }
        ForEach(state.outgoing) { item in
            requestCard(item, heading: "To \(state.name(item.recipientId))") {
                Button("Poke") { Task { await model.act(.poke, on: item.id) } }
                    .disabled(model.busy || model.connectionError != nil ||
                              (item.lastPokedAt.map { Date().timeIntervalSince($0) < 900 } ?? false))
                    .help("Send a reminder. Limit: one poke every 15 minutes per request.")
                Button("Resolve") { Task { await model.act(.resolve, on: item.id) } }
                    .disabled(model.busy || model.connectionError != nil)
            }
        }
        if !state.recentResolved.isEmpty {
            DisclosureGroup("Recently resolved") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(state.recentResolved) { item in
                        requestCard(item, heading: "\(state.name(item.requesterId)) → \(state.name(item.recipientId))") {
                            EmptyView()
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func composer(_ state: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Teammate", selection: $recipient) {
                Text("Choose a teammate").tag(Optional<UUID>.none)
                ForEach(state.members.filter { $0.id != state.viewerId }) { member in
                    Text(member.name).tag(Optional(member.id))
                }
            }
            TextField("What are you waiting for? (240 characters)", text: $description)
                .accessibilityLabel("Blocker description")
            TextField("Slack, email, or ticket link (optional)", text: $source)
                .accessibilityLabel("Optional source link")
            Button("Send blocker") {
                guard let recipient else { return }
                Task {
                    if await model.send(to: recipient, description: description, url: source) {
                        description = ""
                        source = ""
                        self.recipient = nil
                        composing = false
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(recipient == nil || description.trimmingCharacters(in: .whitespaces).isEmpty ||
                      description.unicodeScalars.count > 240 || model.busy || model.connectionError != nil)
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .textFieldStyle(.roundedBorder)
    }

    @ViewBuilder
    private func team(_ state: Snapshot) -> some View {
        Text("Who’s waiting on whom").font(.title3.weight(.semibold))
        if state.open.isEmpty { empty("No open blockers in this workspace.") }
        ForEach(state.open) { item in
            requestCard(item, heading: "\(state.name(item.requesterId)) → \(state.name(item.recipientId))") {
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var weeklyReport: some View {
        HStack {
            Text("Last 7 days").font(.title3.weight(.semibold))
            Spacer()
            Button("Refresh") { Task { await model.loadReport() } }
                .disabled(model.reportLoading || model.connectionError != nil)
        }
        if let report = model.report {
            let totals = report.totals
            Text("Working hours: weekdays 09:00–17:00 · \(report.timeZone)")
                .font(.caption).foregroundStyle(.secondary)
            stat("You waited on others", duration(totals.waitingOnOthersSeconds))
            stat("Others waited on you", duration(totals.othersWaitedOnYouSeconds))
            Divider()
            subheading("Average time to acknowledge · elapsed time")
            stat("Requests you sent", average(totals.sentAckSeconds, count: totals.sentAckCount))
            stat("Requests you received", average(totals.receivedAckSeconds, count: totals.receivedAckCount))
            Divider()
            subheading("Source requests")
            if report.sources.isEmpty { empty("No requests contributed to this period.") }
            ForEach(report.sources) { row in
                let item = row.blocker
                let requester = model.snapshot?.name(item.requesterId) ?? "Requester"
                let recipient = model.snapshot?.name(item.recipientId) ?? "Recipient"
                requestCard(item, heading: "\(requester) → \(recipient)") {
                    Text("\(duration(row.waitingSeconds)) work time · Ack \(row.ackSeconds.map(duration) ?? "—")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if model.reportLoading {
            ProgressView("Loading report…")
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let state = model.snapshot {
                Text("Signed in as \(state.name(state.viewerId))").font(.headline)
                if state.isOwner {
                    subheading("Workspace pairing")
                    Text("Codes invite new teammates and expire after 24 hours. Rotating or revoking a code leaves existing members signed in.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let expiry = state.inviteExpiresAt {
                        Text("Code expires \(expiry.formatted(date: .abbreviated, time: .shortened)).")
                            .font(.caption)
                    }
                    if state.inviteExpiresAt != nil && model.inviteCode == nil {
                        empty("Rotate to copy a new code.")
                    }
                    if let code = model.inviteCode, state.inviteExpiresAt != nil {
                        HStack {
                            Text(code).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(code, forType: .string)
                            }
                        }
                    }
                    HStack {
                        Button(state.inviteExpiresAt == nil ? "Create code" : "Rotate code") {
                            Task { await model.rotateInvite() }
                        }
                        if state.inviteExpiresAt != nil {
                            Button("Revoke code", role: .destructive) { Task { await model.revokeInvite() } }
                        }
                    }
                    .disabled(model.busy || model.connectionError != nil)
                    Divider()
                }
            }
            Toggle("Show floating attention pill", isOn: $model.showPill)
            subheading("Hourly reminders")
            Text("One summary per work hour for open requests that have been waiting at least an hour. Quiet hours use this Mac’s time zone. New requests and pokes can still alert immediately.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                hourPicker("Quiet from", hour: $model.quietStart)
                hourPicker("until", hour: $model.quietEnd)
            }
            if model.quietStart == model.quietEnd { empty("Quiet hours are off.") }
            Button("Enable notifications") { Task { await model.enableNotifications() } }
            if let message = model.notificationMessage { empty(message) }
            Divider()
            Button("Forget this device…", role: .destructive) { forgetConfirmation = true }
                .disabled(model.busy)
                .confirmationDialog("Forget this identity?", isPresented: $forgetConfirmation, titleVisibility: .visible) {
                    Button("Forget this device", role: .destructive) { model.forget() }
                } message: {
                    Text("This removes the local session. This MVP cannot recover the same identity. The workspace and its requests stay on the server.")
                }
        }
    }

    private func requestCard<Footer: View>(
        _ item: Blocker, heading: String, @ViewBuilder footer: () -> Footer
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(heading).font(.subheadline.weight(.semibold))
            Text(item.description).fixedSize(horizontal: false, vertical: true)
            if let link = item.sourceURL {
                Link("Source · \(link.host ?? "Open link")", destination: link)
                    .font(.caption)
                    .help(link.absoluteString)
            }
            if let resolved = item.resolvedAt {
                timestamp("Resolved", resolved)
            }
            if let acknowledged = item.acknowledgedAt {
                timestamp("Acknowledged", acknowledged)
            } else if item.resolvedAt == nil {
                Text("Awaiting acknowledgement").font(.caption).foregroundStyle(.secondary)
            }
            HStack { footer() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func timestamp(_ label: String, _ date: Date) -> some View {
        Text("\(label) · \(date.formatted(date: .abbreviated, time: .standard))")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func stat(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.semibold)
        }
    }

    private func average(_ seconds: Double?, count: Int) -> String {
        guard let seconds, count > 0 else { return "—" }
        return "\(duration(seconds / Double(count))) · \(count)"
    }

    private func duration(_ seconds: Double) -> String {
        let value = Int(seconds.rounded())
        if value < 60 { return "\(value)s" }
        if value < 3600 { return "\(value / 60)m" }
        return "\(value / 3600)h \((value / 60) % 60)m"
    }

    private func hourPicker(_ title: String, hour: Binding<Int>) -> some View {
        Picker(title, selection: hour) {
            ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
    }

    private func notice(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func subheading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
    }

    private func empty(_ message: String) -> some View {
        Text(message).font(.caption).foregroundStyle(.secondary)
    }
}
