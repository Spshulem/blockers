import Foundation

public struct Member: Decodable, Identifiable {
    public let id: UUID
    public let name: String
}

public struct SessionResponse: Decodable {
    public let token: String
    public let userId: UUID
    public let workspaceId: UUID
    public let inviteCode: String?
}

public struct Invite: Decodable {
    public let code: String
    public let expiresAt: Date
}

public struct Blocker: Decodable, Equatable, Identifiable {
    public let id: UUID
    public let requesterId: UUID
    public let recipientId: UUID
    public let description: String
    public let url: String?
    public let createdAt: Date
    public let acknowledgedAt: Date?
    public let resolvedAt: Date?
    public let lastPokedAt: Date?

    public var sourceURL: URL? {
        guard let url, let parts = URLComponents(string: url),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              !url.contains("\\"), url.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return parts.url
    }
}

public struct Snapshot: Decodable {
    public let viewerId: UUID
    public let workspaceId: UUID
    public let workspaceName: String
    public let timeZone: String
    public let isOwner: Bool
    public let inviteExpiresAt: Date?
    public let members: [Member]
    public let open: [Blocker]
    public let recentResolved: [Blocker]

    public var incoming: [Blocker] { open.filter { $0.recipientId == viewerId } }
    public var outgoing: [Blocker] { open.filter { $0.requesterId == viewerId } }

    public func name(_ id: UUID) -> String {
        members.first(where: { $0.id == id })?.name ?? "Teammate"
    }
}

public struct WeeklyReport: Decodable {
    public struct Totals: Decodable {
        public let waitingOnOthersSeconds: Double
        public let othersWaitedOnYouSeconds: Double
        public let sentAckSeconds: Double?
        public let receivedAckSeconds: Double?
        public let sentAckCount: Int
        public let receivedAckCount: Int
    }

    public struct Source: Decodable, Identifiable {
        public let blocker: Blocker
        public let ackSeconds: Double?
        public let waitingSeconds: Double
        public var id: UUID { blocker.id }
    }

    public let from: Date
    public let through: Date
    public let timeZone: String
    public let totals: Totals
    public let sources: [Source]
}
