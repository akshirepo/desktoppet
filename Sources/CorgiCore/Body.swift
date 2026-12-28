#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public struct BodyConfig {
    public var gravity: CGFloat = 2200
    public var walkSpeed: CGFloat = 70
    public var runSpeed: CGFloat = 240
    public var maxJumpUp: CGFloat = 420
    public var maxJumpAcross: CGFloat = 520
    public var jumpClearance: CGFloat = 50
    public var maxFallSpeed: CGFloat = 1800
    /// Something this close to straight above or below it is on neither side.
    public var facingSlack: CGFloat = 24
    /// A pet falling with no floor below is put on the closest one after this many seconds.
    public var maxAdrift: CGFloat = 3
    /// Top speed when floating down gently after roaming.
    public var floatDownSpeed: CGFloat = 420
    /// Room kept free above a roaming corgi's feet so it never slides under the menu bar.
    public var roamHeadroom: CGFloat = 80
    /// How fast a peeking pet slides onto its spot at the display edge (points per second).
    public var peekGlideSpeed: CGFloat = 500
    /// Let go of faster than this, it's thrown and not put down.
    public var flingAbove: CGFloat = 550
    public var fastestFling: CGFloat = 1500
    /// How quickly walking speed catches up with what was asked for, per second (12 gets most of the way in a
    /// tenth of a second). Nil changes speed at once.
    public var walkEase: CGFloat?
    /// The same while it's still going the other way, so it slows down, turns and sets off. Nil uses `walkEase`.
    public var turnEase: CGFloat?
    /// The same for flying to the cursor: it gathers speed, curves round when the cursor moves, and glides to a stop.
    public var roamEase: CGFloat?

    public init() {}
}

public enum BodyMode: Equatable {
    case grounded, airborne, held, roaming, clinging
    /// Hidden behind a display edge, peeking back in (`EdgePeek`). No gravity: the feet stay on the spot.
    case peeking
    /// Running in from past a display's side edge after a switch to another Space (`startEntering`). No gravity
    /// until the feet reach the floor, then it's grounded and still running.
    case entering
}

public enum BodyEvent: Equatable { case landed, bounced, hitEdge, startedFalling }

public final class Body {
    public let config: BodyConfig
    public private(set) var position: CGPoint
    public private(set) var velocity: CGVector = .zero
    public private(set) var mode: BodyMode = .airborne
    public private(set) var standingOn: FloorSegment?
    /// The floor it just hopped down through, ignored as a landing spot until it's below it.
    private var passingThrough: FloorSegment?
    public private(set) var facingRight = true
    /// Set while `mode == .clinging`.
    public private(set) var cling: ClingSpot?
    /// The walking speed asked for, and the speed it's actually going (they differ while easing in or out).
    private var walkVelocity: CGFloat = 0
    public private(set) var groundSpeed: CGFloat = 0
    /// How it's actually moving while roaming; `velocity` is where it wants to go.
    public private(set) var flight: CGVector = .zero
    /// Where a peeking pet's feet belong. It glides there, so snapping to the edge doesn't jump.
    public private(set) var peekTarget: CGPoint?
    /// The floor an entering pet is running onto, and which way (+1 right, -1 left).
    private var entry: (floor: FloorSegment, direction: CGFloat)?

    public init(position: CGPoint, config: BodyConfig = .init()) {
        self.position = position
        self.config = config
    }

    public var isMoving: Bool {
        mode == .airborne || mode == .entering || walkVelocity != 0 || (mode == .roaming && velocity != .zero)
    }

    /// True when walking faster than a stroll, so the animation should be `run`.
    public var isRunning: Bool { mode == .entering || abs(walkVelocity) > config.walkSpeed * 1.6 }

    public func walk(direction: CGFloat, speed: CGFloat) {
        guard mode == .grounded else { return }
        walkVelocity = direction.sign == .minus ? -speed : (direction == 0 ? 0 : speed)
        if direction != 0 { facingRight = direction > 0 }
    }

    /// Walks to exactly `x`, slowing down as it gets there. True once it stands on it.
    public func walk(to x: CGFloat, speed: CGFloat) -> Bool {
        guard mode == .grounded else { return false }
        let dx = x - position.x
        if abs(dx) < 0.6 {
            position.x = x
            walkVelocity = 0
            groundSpeed = 0
            return true
        }
        walk(direction: dx, speed: min(speed, max(20, abs(dx) * (config.walkEase ?? 12) * 0.6)))
        return false
    }

    public func stop() { walkVelocity = 0 }

    public func face(right: Bool) { facingRight = right }

    /// Turns to look at something at `x`. Right above or below it, either way is fine, so it stays as it is and
    /// doesn't turn to and fro with every little move.
    public func face(toward x: CGFloat) {
        if abs(x - position.x) > config.facingSlack { facingRight = x > position.x }
    }

    public func jump(to target: CGPoint) {
        guard mode == .grounded else { return }
        let g = config.gravity
        let apex = max(target.y, position.y) - position.y + config.jumpClearance
        let vy = (2 * g * apex).squareRoot()
        let tUp = vy / g
        let tDown = (2 * (position.y + apex - target.y) / g).squareRoot()
        velocity = CGVector(dx: (target.x - position.x) / (tUp + tDown), dy: vy)
        facingRight = target.x >= position.x
        walkVelocity = 0
        standingOn = nil
        mode = .airborne
    }

    /// Small hop off the end of the current segment, used to get down from a perch.
    public func leap(direction: CGFloat) {
        guard mode == .grounded, let s = standingOn else { return }
        position.x = direction < 0 ? s.minX - 1 : s.maxX + 1
        velocity = CGVector(dx: direction < 0 ? -150 : 150, dy: 250)
        facingRight = direction > 0
        walkVelocity = 0
        standingOn = nil
        mode = .airborne
    }

    /// Hops down through the floor at the bottom of a display onto the display below.
    public func dropThrough() {
        guard mode == .grounded, let s = standingOn else { return }
        passingThrough = s
        velocity = CGVector(dx: facingRight ? 40 : -40, dy: 180)
        walkVelocity = 0
        standingOn = nil
        mode = .airborne
    }

    /// Free flight with no gravity or floors (Chase Me and ball chase).
    public func startRoaming() {
        guard mode != .held else { return }
        mode = .roaming
        standingOn = nil
        velocity = .zero
        walkVelocity = 0
    }

    /// Sets the roaming velocity toward `target`. Stops when within 1pt of it.
    public func roam(toward target: CGPoint, speed: CGFloat) {
        guard mode == .roaming else { return }
        let dx = target.x - position.x, dy = target.y - position.y
        let dist = hypot(dx, dy)
        guard dist > 1 else {
            velocity = .zero
            return
        }
        // Close by it slows down, or it would sail past.
        let speed = config.roamEase.map { min(speed, max(40, dist * $0 * 0.7)) } ?? speed
        velocity = CGVector(dx: dx / dist * speed, dy: dy / dist * speed)
        if abs(dx) > 1 { facingRight = dx > 0 }
    }

    /// How far it still glides when it stops flying now.
    public var glide: CGFloat { config.roamEase.map { hypot(flight.dx, flight.dy) / $0 } ?? 0 }

    /// Holds still in the air while roaming.
    public func hover() {
        guard mode == .roaming else { return }
        velocity = .zero
    }

    /// Ends roaming. The body falls to whatever floor is below; `gently` it floats down instead, slowly enough to
    /// read as coming down on purpose and not as being dropped.
    public func stopRoaming(gently: Bool = false) {
        guard mode == .roaming else { return }
        startFalling()
        gentle = gently
    }

    /// Coming down softly after floating (see `stopRoaming(gently:)`), until it lands or something else happens.
    public var isFloatingDown: Bool { gentle && mode == .airborne }
    private var gentle = false
    /// You threw it: it bounces off the sides of the screen, and a time or two off the floor.
    public private(set) var isFlung = false
    /// Seconds spent falling with no floor below.
    private var adrift: CGFloat = 0

    /// Hold on to a window edge at `contact`. No gravity until `letGo()` or the window goes away.
    public func startClinging(_ spot: ClingSpot, at contact: CGPoint) {
        mode = .clinging
        cling = spot
        position = contact
        velocity = .zero
        walkVelocity = 0
        standingOn = nil
        if spot.edge == .left { facingRight = true }
        if spot.edge == .right { facingRight = false }
    }

    /// Keep holding the same spot as the window moves; falls off if the window is gone.
    @discardableResult
    public func followCling(_ world: World) -> BodyEvent? {
        guard mode == .clinging, let spot = cling else { return nil }
        if let p = ClingFinder.contact(spot, windows: world.windows) {
            position = p
            return nil
        }
        cling = nil
        return startFalling()
    }

    @discardableResult
    public func letGo() -> BodyEvent? {
        guard mode == .clinging else { return nil }
        cling = nil
        return startFalling()
    }

    /// Hide behind a display edge with the feet at `target` (see `EdgePeek.feet`). No gravity until `stopPeeking`.
    public func startPeeking(at target: CGPoint, facingRight: Bool, snap: Bool = false) {
        guard mode != .held else { return }
        mode = .peeking
        peekTarget = target
        // Snapping is for when it starts out of sight behind the screen edge, so there's nothing to glide.
        if snap { position = target }
        cling = nil
        standingOn = nil
        velocity = .zero
        walkVelocity = 0
        self.facingRight = facingRight
    }

    /// Moves the peek spot, e.g. when the draw scale changes the sprite's width.
    public func movePeek(to target: CGPoint) {
        guard mode == .peeking else { return }
        peekTarget = target
    }

    /// Comes out from behind the edge: standing on `floor` (snapped onto it) or, with no floor, falling.
    @discardableResult
    public func stopPeeking(onto floor: FloorSegment?) -> BodyEvent? {
        guard mode == .peeking else { return nil }
        peekTarget = nil
        guard let floor else { return startFalling() }
        position = CGPoint(x: floor.clampX(position.x), y: floor.y)
        standingOn = floor
        mode = .grounded
        return nil
    }

    /// Starts at `x`, out of sight past one end of `floor`, and runs in along it at run speed.
    public func startEntering(onto floor: FloorSegment, from x: CGFloat) {
        guard mode != .held else { return }
        let direction: CGFloat = x < floor.minX ? 1 : -1
        mode = .entering
        entry = (floor, direction)
        position = CGPoint(x: x, y: floor.y)
        cling = nil
        peekTarget = nil
        standingOn = nil
        velocity = .zero
        walkVelocity = direction * config.runSpeed
        facingRight = direction > 0
    }

    public func pickUp() {
        gentle = false
        isFlung = false
        mode = .held
        entry = nil
        cling = nil
        peekTarget = nil
        standingOn = nil
        velocity = .zero
        walkVelocity = 0
    }

    public func moveHeld(to point: CGPoint) {
        guard mode == .held else { return }
        position = point
    }

    /// Lets go of it. `hand` is how fast your hand was going: a quick one throws it.
    public func release(hand: CGVector = .zero) {
        guard mode == .held else { return }
        mode = .airborne
        let speed = hypot(hand.dx, hand.dy)
        isFlung = speed > config.flingAbove
        let k = isFlung ? min(1, config.fastestFling / speed) : 0
        velocity = CGVector(dx: hand.dx * k, dy: hand.dy * k)
        if abs(velocity.dx) > 100 { facingRight = velocity.dx > 0 }
    }

    @discardableResult
    public func apply(_ update: WorldUpdate) -> BodyEvent? {
        guard mode == .grounded, let id = standingOn?.windowID else { return nil }
        if update.vanished.contains(id) {
            return startFalling()
        }
        if let delta = update.moved[id] {
            position.x += delta.dx
            position.y += delta.dy
        }
        return nil
    }

    @discardableResult
    public func step(dt: TimeInterval, world: World) -> BodyEvent? {
        let dt = CGFloat(dt)
        if mode != .grounded { groundSpeed = 0 }
        if mode != .roaming { flight = .zero }
        if mode != .airborne {
            gentle = false
            isFlung = false
            adrift = 0
        }
        switch mode {
        case .clinging:
            return nil
        case .peeking:
            guard let t = peekTarget else { return nil }
            let dx = t.x - position.x, dy = t.y - position.y, d = hypot(dx, dy), stepLength = config.peekGlideSpeed * dt
            position = d <= stepLength ? t : CGPoint(x: position.x + dx / d * stepLength, y: position.y + dy / d * stepLength)
            return nil
        case .held:
            return nil
        case .entering:
            guard let (floor, direction) = entry else { return startFalling() }
            position.x += direction * config.runSpeed * dt
            guard floor.contains(x: position.x) else { return nil }
            entry = nil
            standingOn = floor
            mode = .grounded
            walkVelocity = direction * config.runSpeed
            groundSpeed = walkVelocity
            return nil
        case .grounded:
            guard let segment = world.segment(under: position) else { return startFalling() }
            standingOn = segment
            position.y = segment.y
            let turning = walkVelocity * groundSpeed < 0
            if let ease = turning ? config.turnEase ?? config.walkEase : config.walkEase {
                groundSpeed += (walkVelocity - groundSpeed) * min(1, ease * dt)
                if abs(walkVelocity - groundSpeed) < 2 { groundSpeed = walkVelocity }
            } else {
                groundSpeed = walkVelocity
            }
            guard groundSpeed != 0 else { return nil }
            let nextX = position.x + groundSpeed * dt
            if segment.contains(x: nextX) {
                position.x = nextX
                return nil
            }
            // At a display edge, carry on onto the next display's floor.
            if let crossing = world.crossing(from: segment, direction: groundSpeed, maxJumpUp: config.maxJumpUp) {
                position.x = segment.clampX(nextX)
                switch crossing {
                case .drop: leap(direction: groundSpeed)
                case .jump(let target): jump(to: target)
                }
                return nil
            }
            position.x = segment.clampX(nextX)
            let wasWalking = walkVelocity != 0
            walkVelocity = 0
            groundSpeed = 0
            // Sliding to a stop against the end of the floor isn't running into it.
            return wasWalking ? .hitEdge : nil
        case .roaming:
            let area = world.roamingScreens(headroom: config.roamHeadroom)
            if let ease = config.roamEase {
                let k = min(1, ease * dt)
                flight.dx += (velocity.dx - flight.dx) * k
                flight.dy += (velocity.dy - flight.dy) * k
                if hypot(velocity.dx - flight.dx, velocity.dy - flight.dy) < 2 { flight = velocity }
            } else {
                flight = velocity
            }
            let next = CGPoint(x: position.x + flight.dx * dt, y: position.y + flight.dy * dt)
            if area.isEmpty || rects(area, contain: next) {
                position = next
                return nil
            }
            position = nearestPoint(to: next, in: area)
            velocity = .zero
            flight = .zero
            return .hitEdge
        case .airborne:
            velocity.dy = gentle ? max(velocity.dy - config.gravity * 0.3 * dt, -config.floatDownSpeed)
                : max(velocity.dy - config.gravity * dt, -config.maxFallSpeed)
            // Falling with nothing below (off a display with no display under it): drift toward the nearest floor, and
            // if it has already dropped past every floor, or the drift isn't getting there, put it on the closest one.
            if velocity.dy < 0, !world.hasFloor(below: position) {
                adrift += dt
                let below = world.segments.filter { $0.y <= position.y }
                    .min { abs($0.clampX(position.x) - position.x) < abs($1.clampX(position.x) - position.x) }
                if let floor = below, adrift < config.maxAdrift {
                    // Never slower than a brisk walk, or it would close in on the floor's end without reaching it.
                    let dx = floor.clampX(position.x) - position.x
                    velocity.dx = (dx < 0 ? -1 : 1) * min(900, max(160, abs(dx) * 4))
                } else if let floor = world.segments.min(by: {
                    hypot($0.clampX(position.x) - position.x, $0.y - position.y)
                        < hypot($1.clampX(position.x) - position.x, $1.y - position.y) }) {
                    position = CGPoint(x: floor.clampX(position.x), y: floor.y)
                    return land(on: floor)
                }
            }
            var next = CGPoint(x: position.x + velocity.dx * dt, y: position.y + velocity.dy * dt)
            var hitWall = false
            if isFlung {
                let areas = world.movementScreens
                let inside = rects(areas, contain: position)
                // Come down in the gap beside a higher display, it's past the wall already: then only back is right.
                let leaves = inside ? !rects(areas, contain: CGPoint(x: next.x, y: position.y))
                    : (nearestPoint(to: position, in: areas).x - position.x) * velocity.dx < 0
                if leaves {
                    hitWall = abs(velocity.dx) > 200
                    velocity.dx *= -0.6
                    next.x = position.x
                    facingRight = velocity.dx > 0
                }
                if inside {
                    if next.y > position.y, !rects(areas, contain: CGPoint(x: position.x, y: next.y)) {
                        velocity.dy *= -0.3
                        next.y = position.y
                    }
                }
            }
            if let p = passingThrough, position.y < p.y - 2 { passingThrough = nil }
            if velocity.dy <= 0,
               let landing = world.segments
                .filter({ $0 != passingThrough && $0.contains(x: next.x) && position.y >= $0.y && next.y <= $0.y })
                .max(by: { $0.y < $1.y }) {
                position = CGPoint(x: next.x, y: landing.y)
                // All that wool.
                if isFlung, velocity.dy < -500 {
                    velocity = CGVector(dx: velocity.dx * 0.6, dy: min(-velocity.dy * 0.35, 420))
                    return .bounced
                }
                return land(on: landing)
            }
            position = next
            return hitWall ? .bounced : nil
        }
    }

    /// Pulls the feet into the nearest legal placement area. An unsafe grip is released first.
    @discardableResult
    public func clamp(to areas: [CGRect]) -> BodyEvent? {
        guard !areas.isEmpty, !rects(areas, contain: position) else { return nil }
        position = nearestPoint(to: position, in: areas)
        switch mode {
        case .grounded, .airborne, .clinging, .peeking:
            cling = nil
            peekTarget = nil
            return startFalling()
        case .held, .roaming, .entering:
            velocity = .zero
            return nil
        }
    }

    /// Pulls a pet that has ended up somewhere it can't be back into view. `gripBounds` is the pose's canvas while it
    /// holds on to a window. Returns `.startedFalling` when that took the floor or its grip away.
    @discardableResult
    public func keepOnScreen(_ world: World, gripBounds: CGRect? = nil) -> BodyEvent? {
        switch mode {
        // Hiding past a screen edge and running in from one are meant to be outside the normal area.
        case .peeking, .entering: return nil
        // Standing on a floor, or falling onto one, is where it should be.
        case .grounded where world.segment(under: position) != nil: return nil
        case .airborne:
            // Already falling: only bring it back into view. Its drift toward a floor carries on (see `step`), and
            // nothing new has happened to tell anyone about. On its way up it's jumping to a higher display, past
            // the wall between them.
            if velocity.dy <= 0, !world.hasFloor(below: position), !rects(world.movementScreens, contain: position) {
                position = nearestPoint(to: position, in: world.movementScreens)
                velocity.dy = 0
            }
            return nil
        default: break
        }
        let areas = gripBounds.map { placementRects(world.screens, bounds: $0) } ?? world.movementScreens
        guard clamp(to: areas) == .startedFalling else { return nil }
        clamp(to: world.movementScreens)
        return .startedFalling
    }

    private func land(on floor: FloorSegment) -> BodyEvent {
        velocity = .zero
        standingOn = floor
        mode = .grounded
        gentle = false
        isFlung = false
        adrift = 0
        return .landed
    }

    @discardableResult
    private func startFalling() -> BodyEvent {
        mode = .airborne
        isFlung = false
        entry = nil
        standingOn = nil
        velocity = .zero
        walkVelocity = 0
        return .startedFalling
    }
}
