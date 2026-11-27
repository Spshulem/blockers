import Foundation

public struct NotificationDestination: Equatable {
    public let workspaceID: UUID
    public let recipientID: UUID
    public let blockerID: UUID?

    public init(workspaceID: UUID, recipientID: UUID, blockerID: UUID? = nil) {
        self.workspaceID = workspaceID
        self.recipientID = recipientID
        self.blockerID = blockerID
    }

    public init?(userInfo: [AnyHashable: Any]) {
        guard let workspace = (userInfo["workspace"] as? String).flatMap(UUID.init(uuidString:)),
              let recipient = (userInfo["recipient"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        if let value = userInfo["id"] {
            guard let blocker = (value as? String).flatMap(UUID.init(uuidString:)) else { return nil }
            self.init(workspaceID: workspace, recipientID: recipient, blockerID: blocker)
        } else {
            self.init(workspaceID: workspace, recipientID: recipient)
        }
    }

    public var userInfo: [String: String] {
        var fields = ["workspace": workspaceID.uuidString, "recipient": recipientID.uuidString]
        fields["id"] = blockerID?.uuidString
        return fields
    }

    public func belongsTo(workspaceID: UUID, userID: UUID) -> Bool {
        self.workspaceID == workspaceID && recipientID == userID
    }

    public func blocker(in snapshot: Snapshot) -> Blocker? {
        guard let blockerID, belongsTo(workspaceID: snapshot.workspaceId, userID: snapshot.viewerId) else { return nil }
        return snapshot.open.first { $0.id == blockerID && $0.recipientId == recipientID }
            ?? snapshot.recentResolved.first { $0.id == blockerID && $0.recipientId == recipientID }
    }
}

public struct AttentionSummary: Equatable {
    public let count: Int
    public let destination: NotificationDestination
    public let isOffline: Bool

    public init?(snapshot: Snapshot, isOffline: Bool = false) {
        let unanswered = snapshot.incoming.filter { $0.acknowledgedAt == nil }
        guard !unanswered.isEmpty else { return nil }
        count = unanswered.count
        destination = NotificationDestination(
            workspaceID: snapshot.workspaceId, recipientID: snapshot.viewerId,
            blockerID: unanswered.count == 1 ? unanswered[0].id : nil
        )
        self.isOffline = isOffline
    }
}
