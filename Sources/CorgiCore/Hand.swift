#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// How fast your hand is going, from where it has been in the last moment. That's how hard you throw what's in it.
public struct HandSpeed {
    /// Long enough to even out the steps a mouse moves in, short enough to be the throw and not the way there.
    static let window: TimeInterval = 0.09
    private var track: [(time: TimeInterval, point: CGPoint)] = []

    public init() {}

    public mutating func moved(to p: CGPoint, at now: TimeInterval) {
        track.removeAll { now - $0.time > Self.window }
        track.append((now, p))
    }

    public var lastMoved: TimeInterval { track.last?.time ?? 0 }

    /// Nothing once it has stopped, even for a moment: then you're putting it down.
    public func velocity(at now: TimeInterval) -> CGVector {
        let recent = track.filter { now - $0.time <= Self.window }
        guard let first = recent.first, let last = recent.last, last.time - first.time > 0.01 else { return .zero }
        let t = CGFloat(now - first.time)
        return CGVector(dx: (last.point.x - first.point.x) / t, dy: (last.point.y - first.point.y) / t)
    }
}

/// Rubbing it quickly back and forth with the cursor.
public struct Tickle {
    static let turns = 5
    static let within: TimeInterval = 1.6
    /// A hand that isn't quite still goes back and forth as well.
    static let stroke: CGFloat = 9
    static let again: TimeInterval = 5

    private var times: [TimeInterval] = []
    private var from: CGFloat?
    private var goingRight: Bool?
    private var quietUntil: TimeInterval = 0

    public init() {}

    /// True at the moment it can't keep a straight face any more.
    public mutating func feel(_ x: CGFloat, touching: Bool, at now: TimeInterval) -> Bool {
        guard touching, now >= quietUntil, let start = from else {
            from = touching ? x : nil
            goingRight = nil
            times = []
            return false
        }
        // `from` is as far as the cursor got on this stroke, so a turn counts once it has come back a bit.
        if let right = goingRight, right ? x > start : x < start {
            from = x
        } else if abs(x - start) >= Self.stroke {
            if goingRight != nil { times.append(now) }
            goingRight = x > start
            from = x
        }
        times.removeAll { now - $0 > Self.within }
        guard times.count >= Self.turns else { return false }
        quietUntil = now + Self.again
        times = []
        return true
    }
}
