import Foundation

public struct WorkspaceInvite: Equatable {
    public static let tailnetPort = 8443
    public let code: String
    public let tailnetHost: String?

    public var text: String { tailnetHost.map { "\($0)#\(code)" } ?? code }
    public var serverURL: String? { tailnetHost.map { "https://\($0):\(Self.tailnetPort)" } }

    public init?(code: String, tailnetHost: String? = nil) {
        guard code.utf8.count == 22,
              code.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }),
              tailnetHost.map(Self.isTailnetHost) ?? true else { return nil }
        self.code = code
        self.tailnetHost = tailnetHost?.lowercased()
    }

    public init?(text: String) {
        let pieces = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "#", omittingEmptySubsequences: false)
        switch pieces.count {
        case 1: self.init(code: String(pieces[0]))
        case 2: self.init(code: String(pieces[1]), tailnetHost: String(pieces[0]))
        default: return nil
        }
    }

    static func isTailnetHost(_ host: String) -> Bool {
        guard host.utf8.count <= 253, host.utf8.allSatisfy({ $0 < 128 }) else { return false }
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 4, labels[2] == "ts", labels[3] == "net" else { return false }
        return labels.prefix(2).allSatisfy { label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                && label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }
}
