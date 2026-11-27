import BlockerCore
import SwiftUI

@MainActor
struct RecipientPicker: View {
    let state: Snapshot
    let choose: (Member) -> Void

    @State private var query = ""
    @State private var highlighted: UUID?
    @State private var hovered: UUID?
    @FocusState private var focused: Bool

    private var search: RecipientSearch {
        RecipientSearch(members: state.members, viewerID: state.viewerId, query: query)
    }

    var body: some View {
        let result = search
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                keyboardField
            }
            .padding(8)
            .background(.background, in: RoundedRectangle(cornerRadius: PanelStyle.radius))
            .overlay {
                RoundedRectangle(cornerRadius: PanelStyle.radius)
                    .strokeBorder(focused ? PanelStyle.accent.opacity(0.6) : Color.primary.opacity(0.12))
                    .allowsHitTesting(false)
            }

            if result.matches.isEmpty {
                Text("No teammates match. Try another name.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(result.matches) { member in
                                option(member, suggested: result.unambiguousMatch?.id).id(member.id)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(result.matches.count) * 32, 160))
                    .onChange(of: highlighted) { id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: query) { _ in
                        if let first = result.matches.first { proxy.scrollTo(first.id, anchor: .top) }
                    }
                }
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task {
            await Task.yield()
            focused = true
        }
    }

    private var searchField: some View {
        TextField("Search teammates", text: $query)
            .textFieldStyle(.plain)
            .focused($focused)
            .accessibilityLabel("Search teammates")
            .onSubmit(selectMatch)
            .onChange(of: query) { _ in highlighted = nil }
    }

    @ViewBuilder
    private var keyboardField: some View {
        if #available(macOS 14, *) {
            searchField
                .onKeyPress(.upArrow) { moveHighlight(-1) }
                .onKeyPress(.downArrow) { moveHighlight(1) }
        } else {
            searchField
        }
    }

    private func option(_ member: Member, suggested: UUID?) -> some View {
        Button { choose(member) } label: {
            HStack(spacing: 8) {
                MemberBadge(name: member.name)
                Text(member.name).lineLimit(1)
                Spacer()
                if member.id == (highlighted ?? suggested) {
                    Text("↩").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(rowFill(for: member.id), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(member.name)
        .onHover { inside in
            if inside { hovered = member.id }
            else if hovered == member.id { hovered = nil }
        }
    }

    private func rowFill(for id: UUID) -> Color {
        if highlighted == id { return PanelStyle.accent.opacity(0.16) }
        return hovered == id ? Color.primary.opacity(0.07) : .clear
    }

    private func selectMatch() {
        if let member = search.matches.first(where: { $0.id == highlighted }) ?? search.unambiguousMatch {
            choose(member)
        }
    }

    @available(macOS 14, *)
    private func moveHighlight(_ step: Int) -> KeyPress.Result {
        let members = search.matches
        guard !members.isEmpty else { return .ignored }
        let index = members.firstIndex { $0.id == highlighted }
        let next = index.map { min(max($0 + step, 0), members.count - 1) } ?? (step > 0 ? 0 : members.count - 1)
        highlighted = members[next].id
        return .handled
    }

    private var hint: String {
        if #available(macOS 14, *) { return "↑ ↓ to move · Return to select" }
        return "Select a teammate, or press Return for a clear match."
    }
}
