import Foundation

/// The little occasions it notices: you coming back, a round number of days together, a new level.
public enum Moment: Equatable {
    /// You're back after `after` seconds away. `mood` picks the line (a category in messages.json).
    case welcome(mood: String)
    /// Back after a short while: pleased to see you, nothing to say.
    case glance
    case daysTogether(Int)
    case level(Int)
    case newYear(Int)
}

public enum Moments {
    /// Away this long counts as coming back; shorter is just a pause.
    public static let away: TimeInterval = 10 * 60
    /// Away this long it says something about it.
    public static let missedYou: TimeInterval = 3600
    public static let morning = 5..<12
    /// From this hour, and before `morning`, it's late.
    public static let late = 22

    public static func isLate(_ now: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return hour >= late || hour < morning.lowerBound
    }

    /// What it does when you come back `after` seconds. `lastSeen` is when you were last here.
    public static func comingBack(after: TimeInterval, lastSeen: Date, now: Date, calendar: Calendar = .current) -> Moment? {
        guard after >= away else { return nil }
        let newDay = !calendar.isDate(lastSeen, inSameDayAs: now)
        if newDay, morning.contains(calendar.component(.hour, from: now)) { return .welcome(mood: "morning") }
        return after >= missedYou ? .welcome(mood: "welcomeBack") : .glance
    }

    /// The biggest milestone reached by `days`: a week, a month, 50, then every hundred days and every year.
    public static func milestone(days: Int) -> Int {
        let fixed = [7, 30, 50].last { $0 <= days } ?? 0
        return max(fixed, days / 100 * 100, days / 365 * 365)
    }

    public static func days(from first: Date, to now: Date, calendar: Calendar = .current) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    public static func text(level: Int) -> String { "Level \(level)! We did it ♡" }

    public static func text(days: Int) -> String {
        if days % 365 == 0 { return days == 365 ? "One year together ♡" : "\(days / 365) years together ♡" }
        return days == 7 ? "A week together ♡" : "\(days) days together ♡"
    }
}
