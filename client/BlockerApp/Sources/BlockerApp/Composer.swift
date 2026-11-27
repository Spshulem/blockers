import BlockerCore
import SwiftUI

@MainActor
struct QuickCapture: View {
    @ObservedObject var model: AppModel
    let teammate: Member
    @Binding var draft: BlockerDraft
    let addSource: () -> Void
    let sent: () -> Void
    @FocusState private var quickFieldFocused: Bool

    private var canEdit: Bool { !model.busy && model.connectionError == nil }
    private var canSend: Bool {
        canEdit && draft.fitsQuickSend(to: teammate.id) &&
            (1...240).contains(draft.cleanedDetail.unicodeScalars.count)
    }

    private var detail: Binding<String> {
        Binding(get: { draft.detail }, set: { text in
            draft.recipient = teammate.id
            draft.detail = text
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                MemberBadge(name: teammate.name, size: 16)
                Text("To").foregroundStyle(.secondary)
                Text(teammate.name).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 6)
                let length = draft.cleanedDetail.unicodeScalars.count
                if length > 200 {
                    Text("\(length)/240").monospacedDigit()
                        .foregroundStyle(length > 240 ? Color.red : .secondary)
                }
            }
            .font(.caption)
            .padding(.leading, 2)

            HStack(spacing: 8) {
                TextField("What are you waiting on?", text: detail)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($quickFieldFocused)
                    .onSubmit(send)
                    .accessibilityLabel("Blocker description for \(teammate.name)")
                    .disabled(!canEdit)
                Button(action: addSource) {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add source link")
                .help("Add source link")
                .disabled(!canEdit)
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.callout.weight(.semibold))
                        .frame(width: 14, height: 14)
                }
                .blockerButtonShape(circular: true)
                .blockerPrimaryAction()
                .controlSize(.small)
                .accessibilityLabel("Send blocker to \(teammate.name)")
                .help("Send to \(teammate.name) (Return)")
                .disabled(!canSend)
            }
            .padding(.leading, 2)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
        .overlay {
            RoundedRectangle(cornerRadius: PanelStyle.radius)
                .strokeBorder(quickFieldFocused ? PanelStyle.accent.opacity(0.65) : Color.primary.opacity(0.09))
                .allowsHitTesting(false)
        }
    }

    private func send() {
        guard canSend else { return }
        let description = draft.cleanedDetail
        Task {
            if await model.send(to: teammate.id, description: description, url: "") { sent() }
        }
    }
}

@MainActor
struct ComposerView: View {
    private enum Field: Hashable { case detail, source }

    @ObservedObject var model: AppModel
    let state: Snapshot
    @Binding var draft: BlockerDraft
    let opensSource: Bool
    let sent: () -> Void

    @State private var showsSource = false
    @State private var choosingRecipient = false
    @FocusState private var focused: Field?

    private var recipient: Member? {
        state.members.first { $0.id == draft.recipient && $0.id != state.viewerId }
    }

    private var length: Int { draft.cleanedDetail.unicodeScalars.count }

    private var canSend: Bool {
        model.connectionError == nil && !model.busy && (1...240).contains(length) && recipient != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let recipient, !choosingRecipient {
                editor(for: recipient)
                    .task(id: recipient.id) {
                        if opensSource { showsSource = true }
                        await Task.yield()
                        focused = opensSource && !draft.cleanedDetail.isEmpty ? .source : .detail
                    }
            } else {
                SectionHeading("Who are you waiting on?")
                RecipientPicker(state: state) { member in
                    draft.recipient = member.id
                    choosingRecipient = false
                }
            }
        }
    }

    private func editor(for recipient: Member) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Text("To").font(.caption).foregroundStyle(.secondary)
                MemberBadge(name: recipient.name)
                Text(recipient.name).font(.callout.weight(.medium)).lineLimit(1)
                if state.members.count > 2 {
                    Spacer(minLength: 6)
                    Button("Change") { choosingRecipient = true }
                        .buttonStyle(.link)
                        .accessibilityLabel("Change recipient")
                }
            }
            .accessibilityElement(children: .contain)
            VStack(alignment: .leading, spacing: 6) {
                SectionHeading("What are you waiting on?")
                TextField("e.g. Sign-off on the release notes", text: $draft.detail, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(3...5)
                    .focused($focused, equals: .detail)
                    .accessibilityLabel("Blocker description")
                    .padding(11)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
                    .overlay {
                        RoundedRectangle(cornerRadius: PanelStyle.radius)
                            .strokeBorder(focused == .detail ? PanelStyle.accent.opacity(0.65) : Color.primary.opacity(0.09))
                            .allowsHitTesting(false)
                    }
                if length > 200 {
                    Text("\(length)/240")
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(length > 240 ? Color.red : .secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if showsSource || !draft.source.isEmpty {
                TextField("Paste an HTTP or HTTPS link", text: $draft.source)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused, equals: .source)
                    .accessibilityLabel("Optional source link")
            } else {
                Button {
                    showsSource = true
                    Task {
                        await Task.yield()
                        focused = .source
                    }
                } label: {
                    Label("Add source link", systemImage: "link.badge.plus")
                }
                .buttonStyle(.borderless)
            }
            Divider()
            HStack {
                Spacer()
                Text("⌘↩").font(.caption.monospaced()).foregroundStyle(.secondary).accessibilityHidden(true)
                Button(action: send) {
                    Label(model.busy ? "Sending…" : "Send blocker", systemImage: "arrow.up.right")
                }
                .blockerPrimaryAction()
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .disabled(model.busy)
    }

    private func send() {
        guard canSend, let recipient else { return }
        let description = draft.cleanedDetail
        let source = draft.source
        Task {
            if await model.send(to: recipient.id, description: description, url: source) { sent() }
        }
    }
}
