#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Notices the cursor coming by, and on which side, so the pet can look at it.
public struct Glance {
    /// Nearer than this it's on the pet itself, farther it's none of its business.
    public var reach: ClosedRange<CGFloat> = 50...520
    /// It takes a real move to catch its eye, after a still moment.
    static let far: CGFloat = 60
    static let still: TimeInterval = 1.5

    private var from: CGPoint?
    private var last: CGPoint?
    private var quiet: TimeInterval = 0

    public init() {}

    /// `eyes` is where the pet's eyes are on screen. Says which way to look on the tick the cursor catches its eye.
    public mutating func watch(_ cursor: CGPoint, eyes: CGPoint, facingRight: Bool, dt: TimeInterval) -> Toward? {
        defer { last = cursor }
        if cursor == last {
            quiet += dt
            if quiet >= Self.still { from = cursor }
            return nil
        }
        quiet = 0
        guard let start = from, hypot(cursor.x - start.x, cursor.y - start.y) > Self.far else { return nil }
        let dx = cursor.x - eyes.x, dy = cursor.y - eyes.y
        guard reach.contains(hypot(dx, dy)) else { return nil }
        from = nil
        if dy > abs(dx) * 1.6 { return .up }
        return (dx > 0) == facingRight ? .right : .left
    }
}
