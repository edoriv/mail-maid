import Foundation

/// Stored separately from Apple Mail. No native rule is edited or enabled here.
public struct ScheduledMove: Codable, Equatable {
    public let rule: String
    public let days: String
    public let destination: String
    public let interval: TimeInterval
    public var nextDue: Date

    public init(rule: String, days: String, destination: String, interval: TimeInterval, nextDue: Date) {
        self.rule = rule
        self.days = days
        self.destination = destination
        self.interval = interval
        self.nextDue = nextDue
    }

    public static let supportedIntervals: [TimeInterval] = [3600, 21600, 86400, 604800]
    public var valid: Bool {
        guard !rule.isEmpty, !destination.isEmpty, let n = Int(days), (1...36500).contains(n),
              String(n) == days, Self.supportedIntervals.contains(interval) else { return false }
        return true
    }

    public mutating func advance(after date: Date) {
        nextDue = date.addingTimeInterval(interval)
    }
}
