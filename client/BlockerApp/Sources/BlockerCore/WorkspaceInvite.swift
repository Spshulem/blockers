import Foundation

public struct WorkspaceInvite: Equatable {
    public static let tailnetPort = 8443
    public static let localPort = 4318
    public let code: String
    public let tailnetHost: String?
    public let localAddress: String?
    public var fingerprint: String? { localAddress.flatMap { Self.splitLocalAddress($0)?.1 } }

    public var text: String {
        if let localAddress { return "lan1:\(localAddress)#\(code)" }
        return tailnetHost.map { "\($0)#\(code)" } ?? code
    }

    public var serverURL: String? {
        if let localAddress, let (host, _) = Self.splitLocalAddress(localAddress) {
            return "https://\(host):\(Self.localPort)"
        }
        return tailnetHost.map { "https://\($0):\(Self.tailnetPort)" }
    }

    public init?(code: String, tailnetHost: String? = nil, localAddress: String? = nil) {
        guard Self.isBase64URL(code, length: 22),
              tailnetHost.map(Self.isTailnetHost) ?? true,
              localAddress.map({ Self.splitLocalAddress($0) != nil }) ?? true,
              tailnetHost == nil || localAddress == nil else { return nil }
        self.code = code
        self.tailnetHost = tailnetHost?.lowercased()
        self.localAddress = localAddress
    }

    static func isBase64URL(_ text: String, length: Int) -> Bool {
        text.utf8.count == length &&
            text.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0)
                || (48...57).contains($0) || $0 == 45 || $0 == 95 }
    }

    private static func splitLocalAddress(_ address: String) -> (String, String)? {
        let parts = address.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, isLocalHost(String(parts[0])),
              isBase64URL(String(parts[1]), length: 43) else { return nil }
        return (parts[0].lowercased(), String(parts[1]))
    }

    static func isLocalHost(_ host: String) -> Bool {
        guard host.utf8.allSatisfy({ $0 < 128 }) else { return false }
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 2, labels[1] == "local" else { return false }
        return validLabel(labels[0])
    }

    public init?(text: String) {
        let pieces = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "#", omittingEmptySubsequences: false)
        switch pieces.count {
        case 1: self.init(code: String(pieces[0]))
        case 2:
            if pieces[0].hasPrefix("lan1:") {
                self.init(code: String(pieces[1]), localAddress: String(pieces[0].dropFirst(5)))
            } else {
                self.init(code: String(pieces[1]), tailnetHost: String(pieces[0]))
            }
        default: return nil
        }
    }

    static func isTailnetHost(_ host: String) -> Bool {
        guard host.utf8.count <= 253, host.utf8.allSatisfy({ $0 < 128 }) else { return false }
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 4, labels[2] == "ts", labels[3] == "net" else { return false }
        return labels.prefix(2).allSatisfy(validLabel)
    }

    private static func validLabel(_ label: Substring) -> Bool {
        (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
            && label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }
}
