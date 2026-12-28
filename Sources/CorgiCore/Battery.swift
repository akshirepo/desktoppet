import Foundation

/// The Mac's battery. The pet feels it as its own.
public struct Battery: Equatable {
    public var percent: Int
    public var isPluggedIn: Bool

    public init(percent: Int, isPluggedIn: Bool) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
    }
}

/// How the battery makes it feel, and when to say so: once when it gets low, once when it's nearly empty, and once when
/// you plug it in after either of those.
public struct Drowsiness: Equatable {
    private struct Warning: Equatable {
        var stage: Stage, at: Date
        /// It has been on the charger since, even if that's news to you: what comes after is another time.
        var isPast = false
    }

    public enum Stage: Int, Comparable {
        case low, last, back
        public static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    public static let low = 20, last = 10
    /// A plug that's loose doesn't have it start over each time.
    static let again: TimeInterval = 20 * 60
    /// That it's wide awake again is news for so long. After a long call it's not worth mentioning.
    static let news: TimeInterval = 10 * 60

    /// Nil on a Mac without one.
    public private(set) var battery: Battery?
    private var told: Warning?
    /// Since when it's plugged in after a warning, until it has said so itself.
    private var relievedAt: Date?

    public init() {}

    public mutating func see(_ battery: Battery?, at now: Date) {
        self.battery = battery
        guard let battery, battery.isPluggedIn else {
            relievedAt = nil
            return
        }
        guard told?.isPast == false else { return }
        told?.isPast = true
        relievedAt = now
    }

    /// How far down it is. Plugged in it's never tired, however empty it still is.
    public var stage: Stage? {
        guard let battery, !battery.isPluggedIn, battery.percent <= Self.low else { return nil }
        return battery.percent <= Self.last ? .last : .low
    }

    public var isSleepy: Bool { stage != nil }

    /// What it hasn't told you yet.
    public func due(at now: Date) -> Stage? {
        guard let stage else { return relievedAt.map { now.timeIntervalSince($0) < Self.news } == true ? .back : nil }
        guard let told, !told.isPast || now.timeIntervalSince(told.at) < Self.again else { return stage }
        return stage > told.stage ? stage : nil
    }

    /// You've heard it. Acting it out ahead of time (the debug replay) doesn't count.
    public mutating func tell(_ stage: Stage, at now: Date) {
        if stage == .back {
            relievedAt = nil
        } else if let real = self.stage {
            told = Warning(stage: min(stage, real), at: now)
        }
    }

    /// The category in messages.json for each stage. `{percent}` in its lines is filled in.
    public static func mood(for stage: Stage) -> String {
        switch stage {
        case .low: return "batteryLow"
        case .last: return "batteryLast"
        case .back: return "batteryBack"
        }
    }
}
