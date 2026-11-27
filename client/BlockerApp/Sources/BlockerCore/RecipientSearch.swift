import Foundation

public struct RecipientSearch {
    public let matches: [Member]
    public let unambiguousMatch: Member?

    public init(members: [Member], viewerID: UUID, query: String, locale: Locale = .current) {
        let words = Self.words(query, locale: locale)
        let normalizedQuery = words.joined(separator: " ")
        let ranked = members.filter { $0.id != viewerID }.compactMap { member -> (Member, Int)? in
            let nameWords = Self.words(member.name, locale: locale)
            let name = nameWords.joined(separator: " ")
            if words.isEmpty || name == normalizedQuery { return (member, 0) }
            if name.hasPrefix(normalizedQuery) { return (member, 1) }
            if words.allSatisfy({ word in nameWords.contains { $0.hasPrefix(word) } }) { return (member, 2) }
            if words.allSatisfy({ name.contains($0) }) { return (member, 3) }
            return nil
        }.sorted {
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            let order = $0.0.name.compare($1.0.name, options: [.caseInsensitive, .numeric], locale: locale)
            return order == .orderedSame
                ? $0.0.id.uuidString < $1.0.id.uuidString
                : order == .orderedAscending
        }
        matches = ranked.map { $0.0 }
        if words.isEmpty {
            unambiguousMatch = nil
        } else if ranked.count == 1 || (ranked.first?.1 == 0 && ranked.dropFirst().first?.1 != 0) {
            unambiguousMatch = ranked.first?.0
        } else {
            unambiguousMatch = nil
        }
    }

    private static func words(_ value: String, locale: Locale) -> [String] {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
