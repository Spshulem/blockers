import Foundation

public struct QuietHours {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    func contains(hour: Int) -> Bool {
        if start == end { return false }
        if start < end { return hour >= start && hour < end }
        return hour >= start || hour < end
    }
}

public enum Alert: Equatable {
    case newRequest(Blocker)
    case poke(Blocker)
    case hourly(count: Int)
}

public struct AlertLedger: Codable, Equatable {
    private struct Seen: Codable, Equatable {
        let poke: Date?
    }

    private var seen: [UUID: Seen] = [:]
    private var lastReminderHour: Date?

    public init() {}

    public var trackedIDs: [UUID] { Array(seen.keys) }

    public mutating func consume(
        _ incoming: [Blocker], now: Date, workZone: TimeZone, quietZone: TimeZone, quiet: QuietHours
    ) -> [Alert] {
        var alerts: [Alert] = []
        for item in incoming {
            if let previous = seen[item.id] {
                if let latest = item.lastPokedAt, latest > (previous.poke ?? .distantPast) {
                    alerts.append(.poke(item))
                }
            } else if item.acknowledgedAt == nil {
                alerts.append(.newRequest(item))
            }
        }
        seen = incoming.reduce(into: [:]) { $0[$1.id] = Seen(poke: $1.lastPokedAt) }
        var workCalendar = Calendar(identifier: .gregorian)
        workCalendar.timeZone = workZone
        var quietCalendar = Calendar(identifier: .gregorian)
        quietCalendar.timeZone = quietZone
        let weekday = workCalendar.component(.weekday, from: now)
        let workHour = workCalendar.component(.hour, from: now)
        let quietHour = quietCalendar.component(.hour, from: now)
        if (2...6).contains(weekday), (9..<17).contains(workHour), !quiet.contains(hour: quietHour),
           incoming.contains(where: { now.timeIntervalSince($0.createdAt) >= 3600 }),
           let hourStart = workCalendar.dateInterval(of: .hour, for: now)?.start,
           hourStart > (lastReminderHour ?? .distantPast) {
            lastReminderHour = hourStart
            alerts.append(.hourly(count: incoming.count))
        }
        return alerts
    }
}
