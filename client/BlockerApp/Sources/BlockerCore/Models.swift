import Foundation

public struct Member: Decodable, Equatable, Identifiable {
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
    public fileprivate(set) var acknowledgedAt: Date?
    public let resolvedAt: Date?
    public fileprivate(set) var lastPokedAt: Date?

    public var sourceURL: URL? {
        guard let url, let parts = URLComponents(string: url),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              !url.contains("\\"), url.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return parts.url
    }
}

public struct LocalShare: Decodable, Equatable {
    public let address: String?
}

public struct Snapshot: Decodable, Equatable {
    public let viewerId: UUID
    public let workspaceId: UUID
    public let workspaceName: String
    public let timeZone: String
    public let isOwner: Bool
    public private(set) var inviteExpiresAt: Date?
    public let tailnetHost: String?
    public var localShare: LocalShare?
    public let members: [Member]
    public private(set) var open: [Blocker]
    public private(set) var recentResolved: [Blocker]

    public var incoming: [Blocker] { open.filter { $0.recipientId == viewerId } }
    public var outgoing: [Blocker] { open.filter { $0.requesterId == viewerId } }

    public mutating func apply(_ response: Blocker) {
        // Preserve changes by the other participant already seen by a poll.
        if response.resolvedAt == nil && recentResolved.contains(where: { $0.id == response.id }) { return }
        var item = response
        if let current = open.first(where: { $0.id == item.id }) {
            item.acknowledgedAt = item.acknowledgedAt ?? current.acknowledgedAt
            item.lastPokedAt = [item.lastPokedAt, current.lastPokedAt].compactMap { $0 }.max()
        }
        if item.resolvedAt != nil {
            open.removeAll { $0.id == item.id }
            recentResolved.removeAll { $0.id == item.id }
            recentResolved.insert(item, at: 0)
            if recentResolved.count > 20 { recentResolved.removeLast() }
        } else if let index = open.firstIndex(where: { $0.id == item.id }) {
            open[index] = item
        } else {
            open.insert(item, at: 0)
        }
    }

    public mutating func updateInvite(expiry: Date?) { inviteExpiresAt = expiry }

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
