import Foundation

/// Working side by side for a while: it settles down with a book, asks for nothing, and tells you when the time is up.
public struct Focus: Codable, Equatable {
    /// The lengths to choose from, in minutes.
    public static let lengths = [15, 25, 50]
    /// If you aren't there when it ends it tells you later, but not later than this.
    public static let oldNews: TimeInterval = 15 * 60

    public let minutes: Int
    public let ends: Date

    public init(minutes: Int, from now: Date) {
        self.minutes = minutes
        ends = now.addingTimeInterval(TimeInterval(minutes * 60))
    }

    public func isOver(at now: Date) -> Bool { now >= ends }
    public func isOldNews(at now: Date) -> Bool { now.timeIntervalSince(ends) > Self.oldNews }

    /// Minutes left, rounded up, so it never says 0 while there's time left.
    public func minutesLeft(at now: Date) -> Int { max(0, Int((ends.timeIntervalSince(now) / 60).rounded(.up))) }
}
