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
    public enum Stage: Int, Comparable {
        case low, last, back
        public static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    public static let low = 20, last = 10
    /// A plug that's loose doesn't have it start over each time.
    static let again: TimeInterval = 20 * 60

    /// Nil on a Mac without one.
    public private(set) var battery: Battery?
    private var told: (stage: Stage, at: Date)?
    /// It has said so and you haven't plugged it in since.
    private var isWaiting = false

    public init() {}

    public static func == (a: Drowsiness, b: Drowsiness) -> Bool {
        a.battery == b.battery && a.told?.stage == b.told?.stage && a.told?.at == b.told?.at && a.isWaiting == b.isWaiting
    }

    public mutating func see(_ battery: Battery?) { self.battery = battery }

    /// How far down it is. Plugged in it's never tired, however empty it still is.
    public var stage: Stage? {
        guard let battery, !battery.isPluggedIn, battery.percent <= Self.low else { return nil }
        return battery.percent <= Self.last ? .last : .low
    }

    public var isSleepy: Bool { stage != nil }

    /// What it hasn't told you yet.
    public func due(at now: Date) -> Stage? {
        guard let stage else { return isWaiting && battery?.isPluggedIn == true ? .back : nil }
        guard let told, now.timeIntervalSince(told.at) < Self.again || isWaiting else { return stage }
        return stage > told.stage ? stage : nil
    }

    /// You've heard it. Acting it out ahead of time (the debug replay) doesn't count.
    public mutating func tell(_ stage: Stage, at now: Date) {
        if stage == .back {
            isWaiting = false
        } else if let real = self.stage {
            told = (min(stage, real), now)
            isWaiting = true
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
