import Foundation

/// Decides when the pet asks for something, and how loudly. Everything it wants goes through here, so two wants
/// never talk over each other, and the more it's ignored the longer it leaves you alone.
public struct Asking: Equatable {
    public enum Ask: Equatable {
        /// A small thought bubble and a hopeful look, right where it is.
        case hint(Need)
        /// Comes over to the cursor and asks.
        case visit(Need)
    }

    public var lowThreshold: Double = NeedsConfig.default.lowThreshold
    /// Right after running around it asks for water or food sooner, below this instead of `lowThreshold`.
    public var afterExerciseThreshold = 60.0
    /// Visits are at least this far apart while you're answering them.
    public var gap: TimeInterval = 5 * 60
    /// An ignored visit makes it wait this long, and twice as long after each further one, up to `longestWait`.
    public var ignoredWait: TimeInterval = 20 * 60
    public var longestWait: TimeInterval = 2 * 3600
    /// While something is low it shows a hint this often between visits.
    public var hintEvery: TimeInterval = 15 * 60
    /// With you at the computer but no pets or play for this long, it comes over for attention.
    public var lonelyAfter: TimeInterval = 15 * 60

    public private(set) var ignoredInARow = 0
    private var nextVisit = Date.distantPast
    private var nextHint = Date.distantPast

    public init() {}

    /// What to ask for now, or nil. `blocked` covers everything that should keep it from interrupting. Without
    /// `canVisit` (it's holding on to a window) it only hints.
    public func next(needs: NeedsState, now: Date, secondsSinceInteraction: TimeInterval = 0, blocked: Bool,
                     canVisit: Bool = true, afterExercise: Bool = false) -> Ask? {
        guard !blocked else { return nil }
        let low = Need.allCases.filter { need in
            let worked = afterExercise && (need == .thirst || need == .hunger)
            return needs[need] < (worked ? afterExerciseThreshold : lowThreshold)
        }.min { needs[$0] < needs[$1] }
        if canVisit, isDue(nextVisit, now) {
            if let low { return .visit(low) }
            // Nobody has played with it in a while: come over and ask for a game.
            if secondsSinceInteraction >= lonelyAfter { return .visit(.happiness) }
        }
        if let low, isDue(nextHint, now) { return .hint(low) }
        return nil
    }

    /// Past its time, or so far ahead that the clock must have been set back.
    private func isDue(_ date: Date, _ now: Date) -> Bool { now >= date || date.timeIntervalSince(now) > longestWait }

    public mutating func asked(_ ask: Ask, at now: Date) {
        nextHint = now.addingTimeInterval(hintEvery)
        if case .visit = ask { nextVisit = now.addingTimeInterval(gap) }
    }

    /// It asked and got nothing, or you put it away: the message is "not now".
    public mutating func ignored(at now: Date) {
        let wait = min(longestWait, ignoredWait * pow(2, Double(min(ignoredInARow, 10))))
        ignoredInARow += 1
        nextVisit = now.addingTimeInterval(wait)
    }

    /// You petted it, played with it or gave it something: it may ask again soon.
    public mutating func gotAttention(at now: Date) {
        ignoredInARow = 0
        nextVisit = min(nextVisit, now.addingTimeInterval(gap))
    }

    /// Asks for nothing before `date`: you've only just sat down, or it has just come out of hiding.
    public mutating func hold(until date: Date) {
        nextVisit = max(nextVisit, date)
        nextHint = max(nextHint, date)
    }
}
