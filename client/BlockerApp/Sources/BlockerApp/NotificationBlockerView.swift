import BlockerCore
import SwiftUI

@MainActor
struct NotificationBlockerView: View {
    @ObservedObject var model: AppModel
    let item: Blocker
    let requester: String

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            PageTitle(title: "Blocker")
            HStack(spacing: 7) {
                MemberBadge(name: requester)
                Text("From \(requester)")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                RequestStatus(item: item)
            }
            Text(item.description)
                .font(.system(size: 19, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            if let link = item.sourceURL { SourceLink(link: link) }
            if item.resolvedAt == nil && item.acknowledgedAt == nil {
                Button {
                    Task { await model.act(.acknowledge, on: item.id) }
                } label: {
                    Label("Acknowledge", systemImage: "checkmark")
                }
                .blockerPrimaryAction()
                .blockerButtonShape()
                .disabled(model.busy || model.connectionError != nil)
            }
        }
    }
}
