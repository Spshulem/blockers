import BlockerCore
import SwiftUI

@MainActor
struct InboxView: View {
    @ObservedObject var model: AppModel
    let state: Snapshot
    let openInvites: () -> Void

    private var canAct: Bool { !model.busy && model.connectionError == nil }
    private var needsReply: Int { state.incoming.filter { $0.acknowledgedAt == nil }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .firstTextBaseline) {
                PageTitle(title: "Inbox")
                Spacer(minLength: 8)
                if needsReply > 0 {
                    Label(needsReply == 1 ? "1 needs a reply" : "\(needsReply) need a reply", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PanelStyle.attention)
                }
            }
            if state.incoming.isEmpty && state.outgoing.isEmpty {
                emptyInbox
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

    private var emptyInbox: some View {
        let invite = state.members.count == 1 && state.isOwner
        return HStack(spacing: 12) {
            Image(systemName: invite ? "person.crop.circle.badge.plus" : "checkmark.seal")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(PanelStyle.accent)
                .frame(width: 42, height: 42)
                .background(PanelStyle.accent.opacity(0.10), in: .rect(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(invite ? "Bring in a teammate" : "You’re all caught up").font(.headline)
                Text(invite ? "Share a code to start sending blockers." : "New requests will show up here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if invite {
                Button("Invite", action: openInvites).blockerPrimaryAction()
            }
        }
        .padding(12)
        .background(PanelStyle.accent.opacity(0.045), in: .rect(cornerRadius: PanelStyle.radius))
    }

    @ViewBuilder
    private var activeRequests: some View {
        let incoming = state.incoming.sorted { lhs, rhs in
            if (lhs.acknowledgedAt == nil) != (rhs.acknowledgedAt == nil) { return lhs.acknowledgedAt == nil }
            return lhs.createdAt > rhs.createdAt
        }
        let outgoing = state.outgoing
        if !incoming.isEmpty {
            LazyVStack(alignment: .leading, spacing: 6) {
                SectionHeading("For you", count: incoming.count, symbol: "arrow.down.left", emphasized: true)
                    .padding(.bottom, 2)
                ForEach(incoming) { item in
                    let requester = state.name(item.requesterId)
                    RequestRow(item: item, direction: "From \(requester)", person: requester,
                               emphasized: item.acknowledgedAt == nil) {
                        if item.acknowledgedAt == nil {
                            Button {
                                Task { await model.act(.acknowledge, on: item.id) }
                            } label: {
                                Label("Acknowledge", systemImage: "checkmark")
                            }
                            .buttonStyle(QueueActionStyle(emphasized: true))
                            .disabled(!canAct)
                        }
                    }
                }
            }
        }
        if !outgoing.isEmpty {
            LazyVStack(alignment: .leading, spacing: 6) {
                SectionHeading("Waiting on others", count: outgoing.count, symbol: "arrow.up.right")
                    .padding(.bottom, 2)
                ForEach(outgoing) { item in
                    let recipient = state.name(item.recipientId)
                    RequestRow(item: item, direction: "To \(recipient)", person: recipient) {
                        HStack(spacing: 6) {
                            if let lastPoke = item.lastPokedAt {
                                TimelineView(.periodic(from: lastPoke, by: 15)) { context in
                                    poke(item, enabled: context.date.timeIntervalSince(lastPoke) >= 900)
                                }
                            } else {
                                poke(item, enabled: true)
                            }
                            Button("Resolve") { Task { await model.act(.resolve, on: item.id) } }
                                .buttonStyle(QueueActionStyle())
                                .disabled(!canAct)
                        }
                    }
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
            PageTitle(title: "Team", subtitle: state.members.count == 1 ? "1 teammate" : "\(state.members.count) teammates")
            if state.isOwner && state.members.count == 1 { invite }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("Open blockers", count: state.open.count, symbol: "arrow.left.arrow.right")
                if state.open.isEmpty {
                    EmptyQueue(icon: "checkmark.circle", title: "No open blockers", detail: "You’ll see who’s waiting on whom here.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(state.open) { item in
                            teamRow(item)
                            if item.id != state.open.last?.id { Divider().padding(.horizontal, 10) }
                        }
                    }
                    .background(Color.primary.opacity(0.036), in: .rect(cornerRadius: PanelStyle.radius))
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
                                .blockerButtonShape()
                                .accessibilityLabel("Send a blocker to \(member.name)")
                                .disabled(model.connectionError != nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func teamRow(_ item: Blocker) -> some View {
        let direction = "\(state.name(item.requesterId)) → \(state.name(item.recipientId))"
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(PanelStyle.accent).accessibilityHidden(true)
                Text(direction).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).help(direction)
                Spacer(minLength: 0)
                RequestStatus(item: item, condensed: true)
                if let url = item.sourceURL {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right").font(.caption.weight(.medium)).foregroundStyle(PanelStyle.accent)
                            .frame(width: 16, height: 16)
                    }
                    .accessibilityLabel("Open source link: \(url.host ?? "website")")
                    .help(url.absoluteString)
                }
            }
            Text(item.description).font(.callout).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private var invite: some View {
        let expiry = state.inviteExpiresAt.flatMap { $0 > Date() ? $0 : nil }
        let active = expiry != nil
        let code = active ? model.inviteCode : nil
        let tailnet = state.tailnetHost != nil
        let local = state.localShare
        let shared = tailnet || local?.address != nil
        let mustShare = !tailnet && local != nil && !shared
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Invite teammates", systemImage: "person.badge.plus")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if (active && !mustShare) || (tailnet && local != nil) || local?.address != nil {
                    Menu {
                        if active {
                            Button("Rotate and copy code") { Task { await model.rotateAndCopyInvite() } }
                            Button("Revoke code", role: .destructive) { Task { await model.revokeInvite() } }
                        }
                        if tailnet && local != nil {
                            Button(local?.address == nil ? "Share and copy local invite" : "Copy local invite") {
                                Task { await model.shareAndCopyInvite() }
                            }
                        }
                        if local?.address != nil {
                            Button("Stop local sharing") { Task { await model.setLocalSharing(false) } }
                        }
                    } label: {
                        Image(systemName: "ellipsis").accessibilityLabel("Manage invite code")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(model.busy || model.connectionError != nil)
                }
            }
            if mustShare {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Invite someone on the same Wi-Fi or Ethernet network. Keep Blocker open on this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task { await model.shareAndCopyInvite() }
                    } label: {
                        Label("Share and copy invite", systemImage: "doc.on.doc")
                    }
                    .blockerPrimaryAction()
                    .disabled(model.busy || model.connectionError != nil)
                }
            } else if let code {
                HStack {
                    if shared {
                        Text(tailnet ? "Tailscale invite ready" : "Local invite ready").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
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
            if shared {
                Text(tailnet ? "Teammates can join from your Tailscale network."
                             : "Teammates can join on the same Wi-Fi or Ethernet. Keep Blocker open on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
    }
}

struct RequestRow<Actions: View>: View {
    let item: Blocker
    let direction: String
    var person: String? = nil
    var emphasized = false
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let person { MemberBadge(name: person, size: 19) }
                Text(direction)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(direction)
                Spacer(minLength: 4)
                if emphasized {
                    Circle().fill(PanelStyle.attention).frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                }
            }
            Text(item.description)
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: 9) {
                if !emphasized {
                    RequestStatus(item: item)
                } else if item.sourceURL == nil {
                    Text("Sent \(item.createdAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let url = item.sourceURL { SourceLink(link: url) }
                Spacer(minLength: 0)
                actions().controlSize(.small).layoutPriority(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: PanelStyle.radius)
                .fill(emphasized ? PanelStyle.accent.opacity(0.075) : Color.primary.opacity(0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: PanelStyle.radius)
                .strokeBorder(emphasized ? PanelStyle.accent.opacity(0.13) : Color.primary.opacity(0.05))
                .allowsHitTesting(false)
        }
    }

}

struct RequestStatus: View {
    let item: Blocker
    var condensed = false

    var body: some View {
        let label = if item.resolvedAt != nil { "Resolved" }
            else if item.acknowledgedAt != nil { "Acknowledged" }
            else { "Awaiting reply" }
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
            if !condensed {
                if let time {
                    Text("\(label) · \(time.formatted(date: .omitted, time: .shortened))")
                } else {
                    Text(label)
                }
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
