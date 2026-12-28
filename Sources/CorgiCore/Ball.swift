#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// A ball that drifts around the visible screen area on a smooth random path and pops after `lifetime`. Take it out of
/// the air and it's yours to throw: from then on it falls and bounces.
public final class Ball {
    public enum State: Equatable {
        /// Only just thrown. It starts right by the pet's nose, so it isn't caught before it has flown a bit.
        case rising
        case loose
        case inYourHand
        /// The pet has brought it back and it hangs there for you to take.
        case offered
    }
    /// A throw can't be faster than this, or you'd never see it.
    static let fastest: CGFloat = 1700
    static let gravity: CGFloat = 1500
    /// How long it waits for you to take it.
    static let offer: TimeInterval = 9

    public var speed: CGFloat = 180
    public var lifetime: TimeInterval = 30
    public var waypointEvery: ClosedRange<Double> = 1...2
    public private(set) var position: CGPoint
    public private(set) var waypoint: CGPoint
    public private(set) var age: TimeInterval = 0
    /// How far it has turned, in radians: it rolls the way it goes.
    public private(set) var angle: CGFloat = 0
    public private(set) var area: [CGRect]
    private var velocity: CGVector
    private var untilNewWaypoint: TimeInterval = 0
    private var isHeld = false
    private var falls = false
    private var isOffered = false
    /// It can be caught from this age on.
    private var loose: TimeInterval = 0.9
    /// You threw it, so it's you the pet brings it back to.
    public private(set) var thrownByHand = false
    private var rng: any RandomNumberGenerator

    /// `toss` is how fast it leaves your hand.
    public init(start: CGPoint, screens: [CGRect], toss: CGVector = .zero, rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.rng = rng
        velocity = toss
        area = Ball.area(for: screens)
        position = nearestPoint(to: start, in: area)
        waypoint = position
    }

    /// Visible frames minus side and top margins, lifted 30pt off the floor.
    public static func area(for screens: [CGRect], reachableFrom feetAreas: [CGRect]? = nil) -> [CGRect] {
        let areas = insetRects(screens, side: 20, top: 40).map {
            CGRect(x: $0.minX, y: $0.minY + 30, width: $0.width, height: max(0, $0.height - 30))
        }
        guard let feetAreas else { return areas }
        // Ball chase targets the mouth, 30pt above the feet. Preserve the ball's existing margins.
        return zip(areas, feetAreas).map { $0.intersection($1.offsetBy(dx: 0, dy: 30)) }
            .filter { !$0.isNull }
    }

    /// The one it has brought back. It floats up to `spot`, and after a while the pet has it itself.
    public init(offeredFrom start: CGPoint, to spot: CGPoint, area: [CGRect]) {
        rng = SystemRandomNumberGenerator()
        velocity = .zero
        self.area = area
        position = nearestPoint(to: start, in: area)
        waypoint = nearestPoint(to: spot, in: area)
        isOffered = true
        loose = Self.offer
    }

    public var state: State { isHeld ? .inYourHand : age >= loose ? .loose : isOffered ? .offered : .rising }

    public var popped: Bool { age >= lifetime && !isHeld }

    /// It's in your hand, which is there now.
    public func hold(at p: CGPoint) {
        isHeld = true
        isOffered = false
        velocity = .zero
        angle -= (p.x - position.x) / Ball.roll
        position = nearestPoint(to: p, in: area)
    }

    /// Lets go of it. `hand` is how fast your hand was going.
    public func letGo(hand: CGVector) {
        guard isHeld else { return }
        isHeld = false
        falls = true
        thrownByHand = true
        let speed = hypot(hand.dx, hand.dy), k = speed > Self.fastest ? Self.fastest / speed : 1
        velocity = CGVector(dx: hand.dx * k, dy: hand.dy * k)
        loose = age + 0.35
        lifetime = max(lifetime, age + 30)
    }

    private func random() -> CGFloat {
        CGFloat(Double(rng.next() >> 11) / Double(1 << 53))
    }

    private func pickWaypoint() {
        guard !area.isEmpty else { return }
        let r = area[Int(random() * CGFloat(area.count)) % area.count]
        waypoint = CGPoint(x: r.minX + random() * r.width, y: r.minY + random() * r.height)
        let lo = waypointEvery.lowerBound, hi = waypointEvery.upperBound
        untilNewWaypoint = lo + Double(random()) * (hi - lo)
    }

    /// Monitors changed: pull the ball and its waypoint back inside what is left.
    public func setScreens(_ screens: [CGRect]) {
        setArea(Ball.area(for: screens))
    }

    public func setArea(_ area: [CGRect]) {
        self.area = area
        position = nearestPoint(to: position, in: area)
        if !rects(area, contain: waypoint) { pickWaypoint() }
    }

    public func step(dt: TimeInterval) {
        age += dt
        if isHeld { return }
        if falls { return fall(CGFloat(dt)) }
        if state == .offered {
            let k = min(1, CGFloat(dt) * 5)
            position = CGPoint(x: position.x + (waypoint.x - position.x) * k,
                               y: position.y + (waypoint.y - position.y) * k + CGFloat(sin(age * 4)) * 8 * CGFloat(dt))
            return
        }
        untilNewWaypoint -= dt
        if untilNewWaypoint <= 0 { pickWaypoint() }
        let dx = waypoint.x - position.x, dy = waypoint.y - position.y
        let dist = max(hypot(dx, dy), 0.001)
        let desired = CGVector(dx: dx / dist * speed, dy: dy / dist * speed)
        let k = min(1, CGFloat(dt) * 3)
        velocity = CGVector(dx: velocity.dx + (desired.dx - velocity.dx) * k,
                            dy: velocity.dy + (desired.dy - velocity.dy) * k)
        let next = CGPoint(x: position.x + velocity.dx * CGFloat(dt), y: position.y + velocity.dy * CGFloat(dt))
        let last = position
        position = nearestPoint(to: next, in: area)
        angle -= (position.x - last.x) / Ball.roll
    }

    /// Thrown: it bounces off the sides and the floor, and rolls until it's still.
    private func fall(_ dt: CGFloat) {
        velocity.dy -= Self.gravity * dt
        var next = CGPoint(x: position.x + velocity.dx * dt, y: position.y + velocity.dy * dt)
        if !rects(area, contain: CGPoint(x: next.x, y: position.y)) {
            velocity.dx *= -0.75
            next.x = position.x
        }
        if !rects(area, contain: CGPoint(x: next.x, y: next.y)) {
            next.y = nearestPoint(to: next, in: area).y
            velocity.dy = abs(velocity.dy) < 90 ? 0 : velocity.dy * -0.68
            velocity.dx *= max(0, 1 - dt * 2.2)
            if abs(velocity.dx) < 6 { velocity.dx = 0 }
        }
        angle -= (next.x - position.x) / Ball.roll
        position = next
    }

    /// How far it travels for each radian it turns.
    static let roll: CGFloat = 20
}
