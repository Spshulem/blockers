import BlockerCore
import SwiftUI

@MainActor
struct InboxView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot

    private var canAct: Bool { !model.busy && model.connectionError == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            if state.incoming.isEmpty && state.outgoing.isEmpty {
                if state.members.count == 1 && state.isOwner {
                    EmptyQueue(icon: "person.crop.circle.badge.plus", title: "Invite a teammate",
                               detail: "Share an invite code to send your first blocker.")
                } else {
                    EmptyQueue(icon: "tray", title: "You’re caught up", detail: "Incoming and outgoing blockers will appear here.")
                }
            } else {
                activeRequests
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

    @ViewBuilder
    private var activeRequests: some View {
        let incoming = state.incoming.sorted { lhs, rhs in
            if (lhs.acknowledgedAt == nil) != (rhs.acknowledgedAt == nil) { return lhs.acknowledgedAt == nil }
            return lhs.createdAt > rhs.createdAt
        }
        let outgoing = state.outgoing
        if !incoming.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("For you", count: incoming.count)
                ForEach(incoming) { item in
                    RequestRow(item: item, direction: "From \(state.name(item.requesterId))") {
                        if item.acknowledgedAt == nil {
                            Button("Acknowledge") { Task { await model.act(.acknowledge, on: item.id) } }
                                .buttonStyle(.bordered)
                                .disabled(!canAct)
                        }
                    }
                    if item.id != incoming.last?.id { Divider() }
                }
            }
        }
        if !outgoing.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("Waiting on others", count: outgoing.count)
                ForEach(outgoing) { item in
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
                    if item.id != outgoing.last?.id { Divider() }
                }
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
                        MemberBadge(name: member.name)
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
                RequestStatus(item: item)
                if let url = item.sourceURL { SourceLink(link: url) }
                Spacer(minLength: 0)
                actions().controlSize(.small).layoutPriority(1)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}

struct RequestStatus: View {
    let item: Blocker

    var body: some View {
        let label = if item.resolvedAt != nil { "Resolved" }
            else if item.acknowledgedAt != nil { "Acknowledged" }
            else { "Unacknowledged" }
        let symbol = if item.resolvedAt != nil { "checkmark.circle.fill" }
            else if item.acknowledgedAt != nil { "checkmark.circle" }
            else { "circle.dotted" }
        let time = item.resolvedAt ?? item.acknowledgedAt
        let hint = time.map { "\(label) \($0.formatted(date: .abbreviated, time: .standard))" }
            ?? "\(label); sent \(item.createdAt.formatted(date: .abbreviated, time: .standard))"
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
