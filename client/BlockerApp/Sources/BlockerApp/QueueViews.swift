import BlockerCore
import SwiftUI

@MainActor
struct InboxView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot
    let invite: () -> Void

    private var canAct: Bool { !model.busy && model.connectionError == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("For you", count: state.incoming.count)
                if state.incoming.isEmpty {
                    EmptyQueue(icon: "tray", title: "You’re caught up", detail: "New blockers for you will appear here.")
                } else {
                    let incoming = state.incoming.sorted { lhs, rhs in
                        if (lhs.acknowledgedAt == nil) != (rhs.acknowledgedAt == nil) { return lhs.acknowledgedAt == nil }
                        return lhs.createdAt > rhs.createdAt
                    }
                    ForEach(incoming) { item in
                        RequestRow(item: item, direction: "From \(state.name(item.requesterId))") {
                            if item.acknowledgedAt == nil {
                                Button("Acknowledge") { Task { await model.act(.acknowledge, on: item.id) } }
                                    .buttonStyle(.bordered)
                                    .disabled(!canAct)
                            }
                        }
                        Divider()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("Waiting on others", count: state.outgoing.count)
                if state.outgoing.isEmpty {
                    EmptyQueue(icon: "arrow.up.right", title: "Nothing pending",
                               detail: state.members.count == 1 ? "Invite a teammate to send your first blocker." : "Requests you send will appear here.")
                    if state.members.count == 1 && state.isOwner {
                        Button("Invite a teammate", action: invite).buttonStyle(.link)
                    }
                } else {
                    ForEach(state.outgoing) { item in
                        RequestRow(item: item, direction: "To \(state.name(item.recipientId))") {
                            HStack(spacing: 6) {
                                if let lastPoke = item.lastPokedAt {
                                    TimelineView(.periodic(from: lastPoke, by: 15)) { context in
                                        poke(item, enabled: context.date.timeIntervalSince(lastPoke) >= 900)
                                    }
                                } else {
                                    poke(item, enabled: true)
                                }
                                Button("Resolve") { Task { await model.act(.resolve, on: item.id) } }
                                    .buttonStyle(.bordered)
                                    .disabled(!canAct)
                            }
                        }
                        Divider()
                    }
                }
            }
            if !state.recentResolved.isEmpty {
                DisclosureGroup("Recently resolved") {
                    ForEach(state.recentResolved) { item in
                        RequestRow(item: item, direction: "\(state.name(item.requesterId)) → \(state.name(item.recipientId))") {
                            EmptyView()
                        }
                    }
                }
                .font(.callout)
            }
        }
    }

    private func poke(_ item: Blocker, enabled: Bool) -> some View {
        Button("Poke") { Task { await model.act(.poke, on: item.id) } }
            .buttonStyle(.borderless)
            .disabled(!canAct || !enabled)
            .help(enabled ? "Send one reminder" : "Pokes are limited to one every 15 minutes")
    }
}

@MainActor
struct TeamView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot
    let request: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if state.isOwner && state.members.count == 1 { invite }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("Open blockers", count: state.open.count)
                if state.open.isEmpty {
                    EmptyQueue(icon: "checkmark.circle", title: "No open blockers", detail: "You’ll see who’s waiting on whom here.")
                } else {
                    ForEach(state.open) { item in
                        RequestRow(item: item, direction: "\(state.name(item.requesterId)) → \(state.name(item.recipientId))") {
                            EmptyView()
                        }
                        Divider()
                    }
                }
            }
            if state.isOwner && state.members.count > 1 { invite }
            VStack(alignment: .leading, spacing: 2) {
                SectionHeading("Teammates", count: state.members.count)
                    .padding(.bottom, 4)
                ForEach(state.members) { member in
                    HStack(spacing: 8) {
                        Text(String(member.name.prefix(1)).uppercased())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(.quaternary, in: Circle())
                            .accessibilityHidden(true)
                        Text(member.name).font(.callout).lineLimit(1)
                        Spacer(minLength: 6)
                        if member.id == state.viewerId {
                            Text("You").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Button("Request…") { request(member.id) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Send a blocker to \(member.name)")
                                .disabled(model.connectionError != nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var invite: some View {
        let expiry = state.inviteExpiresAt.flatMap { $0 > Date() ? $0 : nil }
        let active = expiry != nil
        let code = active ? model.inviteCode : nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Invite teammates", systemImage: "person.badge.plus")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if active {
                    Menu {
                        Button("Rotate and copy code") { Task { await model.rotateAndCopyInvite() } }
                        Button("Revoke code", role: .destructive) { Task { await model.revokeInvite() } }
                    } label: {
                        Image(systemName: "ellipsis").accessibilityLabel("Manage invite code")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(model.busy || model.connectionError != nil)
                }
            }
            if let code {
                HStack {
                    Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Spacer(minLength: 6)
                    Button {
                        model.copyInvite()
                    } label: {
                        Label("Copy code", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(active ? "Rotating invalidates the old code." : "Codes allow teammates to join for 24 hours.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Button(active ? "Rotate and copy" : "Create and copy") {
                        Task { await model.rotateAndCopyInvite() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy || model.connectionError != nil)
                }
            }
            if let expiry {
                Text("Expires \(expiry.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
    }
}

struct RequestRow<Actions: View>: View {
    let item: Blocker
    let direction: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(direction)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(item.description)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: 9) {
                status
                if let url = item.sourceURL { SourceLink(link: url) }
                Spacer(minLength: 0)
                actions().controlSize(.small).layoutPriority(1)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var status: some View {
        let label = if item.resolvedAt != nil { "Resolved" }
            else if item.acknowledgedAt != nil { "Acknowledged" }
            else { "Awaiting reply" }
        let symbol = if item.resolvedAt != nil { "checkmark.circle.fill" }
            else if item.acknowledgedAt != nil { "checkmark.circle" }
            else { "circle.dotted" }
        let time = item.resolvedAt ?? item.acknowledgedAt
        let hint = time.map { "\(label) \($0.formatted(date: .abbreviated, time: .standard))" } ?? label
        let details = if item.resolvedAt != nil, let acknowledged = item.acknowledgedAt {
            hint + "; acknowledged \(acknowledged.formatted(date: .abbreviated, time: .standard))"
        } else {
            hint
        }
        return Label {
            if let time {
                Text("\(label) · \(time.formatted(date: .omitted, time: .shortened))")
            } else {
                Text(label)
            }
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(item.acknowledgedAt != nil && item.resolvedAt == nil ? PanelStyle.accent : .secondary)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(details)
        .accessibilityLabel(details)
    }
}
