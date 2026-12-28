#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The weight behind the drawings: it leans into a start and rocks when it stops, swings from your hand, tips its nose
/// up when it flies up, and stretches a little as it falls. The art gives the pose, this moves the whole picture, always
/// on springs, so nothing starts or stops dead. At rest it's exactly straight, which keeps the pixels crisp.
public struct BodyMotion {
    /// Turned by this much, counterclockwise, around `pivot`.
    public private(set) var angle: CGFloat = 0
    /// Height above the feet of the point it turns around: the feet, or your hand while you hold it.
    public private(set) var pivot: CGFloat = 0
    /// Taller than drawn above 1, squashed below.
    public private(set) var stretch: CGFloat = 1
    /// How far above its spot it's drawn, for the bobbing when it hangs in the air.
    public private(set) var lift: CGFloat = 0

    /// As wide as it needs to be to keep about the same volume.
    public var widen: CGFloat { 1 - (stretch - 1) * 0.7 }

    private var spin: CGFloat = 0
    private var stretchSpeed: CGFloat = 0
    private var bobbing: CGFloat = 0
    private var bobTime: CGFloat = 0
    private var lastPosition: CGPoint?
    private var lastVelocity = CGVector.zero
    private var pull: CGFloat = 0

    /// The most it swings from your hand, and leans on its feet.
    static let widestSwing: CGFloat = 0.8
    static let deepestLean: CGFloat = 0.09

    public init() {}

    /// A push down (negative) or up on its height, as on a soft landing. It springs back.
    public mutating func bump(_ speed: CGFloat) { stretchSpeed += speed }

    /// `grip` is how high above its feet you hold it.
    public mutating func step(dt: TimeInterval, body: Body, grip: CGFloat) {
        let dt = CGFloat(dt)
        guard dt > 0 else { return }
        // Measured from where it went, so it feels every kind of movement, a hand's too.
        let p = body.position
        let v = lastPosition.map { CGVector(dx: (p.x - $0.x) / dt, dy: (p.y - $0.y) / dt) } ?? .zero
        // A jump of the whole pet (to another display, behind an edge) isn't a movement.
        let carried = hypot(v.dx, v.dy) > 6000
        let push = carried ? 0 : (v.dx - lastVelocity.dx) / dt
        lastVelocity = carried ? .zero : v
        lastPosition = p
        // The mouse moves in steps, so what it does is averaged over a few of them.
        pull += (min(max(push, -9000), 9000) - pull) * min(1, dt * 25)

        let held = body.mode == .held
        pivot += ((held ? grip : 0) - pivot) * min(1, dt * (held ? 30 : 9))
        if pivot < 0.5 && !held { pivot = 0 }

        var lean: CGFloat = 0, tall: CGFloat = 1
        switch body.mode {
        case .grounded, .entering:
            // Leaning into a start is clockwise when it goes right.
            lean = min(max(-pull / 22000, -Self.deepestLean), Self.deepestLean)
        case .roaming:
            let speed = hypot(v.dx, v.dy)
            if speed > 25 {
                let climb = atan2(v.dy, max(abs(v.dx), 60)) * 0.2
                lean = (body.facingRight ? climb : -climb) - min(max(pull / 26000, -0.06), 0.06)
            }
        case .airborne:
            tall = 1 + min(abs(v.dy) / 1800, 1) * 0.07
            // Thrown, it goes headfirst.
            if body.isFlung { lean = min(max(-v.dx / 1800, -0.6), 0.6) }
        case .held:
            tall = 1.02
        case .clinging, .peeking:
            break
        }

        let floating = body.mode == .roaming
        bobbing += ((floating ? 1 : 0) - bobbing) * min(1, dt * 3)
        bobTime = bobbing < 0.01 && !floating ? 0 : bobTime + dt
        lift = bobbing < 0.01 ? 0 : 2.4 * bobbing * sin(bobTime * 2 * .pi * 0.8)

        // Small steps: a stiff spring at 30 fps would ring.
        let steps = max(1, Int((dt * 120).rounded(.up))), h = dt / CGFloat(steps)
        for _ in 0..<steps {
            if held {
                // A weight hanging from your hand.
                spin += (-52 * sin(angle) - 1.7 * spin - pull / 65) * h
            } else {
                spin += ((lean - angle) * 190 - 11 * spin) * h
            }
            angle += spin * h
            stretchSpeed += ((tall - stretch) * 420 - 15 * stretchSpeed) * h
            stretch += stretchSpeed * h
        }
        if abs(angle) > Self.widestSwing {
            angle = min(max(angle, -Self.widestSwing), Self.widestSwing)
            spin = 0
        }
        stretch = min(max(stretch, 0.85), 1.15)
        if !held && lean == 0 || abs(lean) < 0.002, abs(angle) < 0.004, abs(spin) < 0.03 {
            angle = 0
            spin = 0
        }
        if tall == 1, abs(stretch - 1) < 0.004, abs(stretchSpeed) < 0.03 {
            stretch = 1
            stretchSpeed = 0
        }
    }
}
