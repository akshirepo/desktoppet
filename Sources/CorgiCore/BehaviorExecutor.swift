#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public final class BehaviorExecutor {
    public var targetX: CGFloat?
    public var speedScale: CGFloat = 1
    /// Home spot for `goHome`. Set by the caller whenever screens change.
    public var home: CGPoint?
    /// Live ball position for `ballChase`. Set by the caller every tick; nil once the ball is gone.
    public var ballPosition: CGPoint?
    /// Called once when the corgi reaches the ball.
    public var onBallCaught: (() -> Void)?
    public private(set) var carryingBall = false
    /// How close `chaseMe` gets to the cursor before it waits. Must exceed the sprite's reach from its feet
    /// (about 113pt at the default scale) so a waiting corgi never sits under the cursor and takes its clicks.
    public var followDistance: CGFloat = 120
    public var catchRadius: CGFloat = 30
    public var ballState = Ball.State.loose
    /// You threw it, so once it's caught it comes back to you.
    public var bringsBallBack = false
    /// Called when it's there with the ball and holds it out to you.
    public var onBallOffered: (() -> Void)?
    /// A visit goes after the cursor again only when it's farther off than this, and has stopped.
    public var visitReach: CGFloat = 420
    /// The cursor counts as stopped after this many steps without moving (half a second at 30 fps).
    private static let stoppedSteps = 15
    /// `askCare` has reached the cursor and waits there.
    public private(set) var isVisiting = false
    private var stillSteps = 0
    private var lastCursor: CGPoint?
    /// `chaseCursor` runs up to this close, then stands and watches. It sets off again once the cursor is well away
    /// and it has caught its breath, so a cursor that moves a little doesn't have it up and down.
    private static let caughtDistance: CGFloat = 30, chaseAgainDistance: CGFloat = 140, breatherSteps = 20
    private var breather: Int?
    private enum BallPhase { case chasing, holding, bringing, dropping }
    /// How long it hangs in the air hugging the ball it caught, a little over a second.
    private static let hugSteps = 36
    private var hugged = 0
    /// It doesn't run after you with the ball for longer than this.
    private static let bringSteps = 420
    private var brought = 0
    private var ballPhase: BallPhase = .chasing
    private var rng: any RandomNumberGenerator
    private var zoomDirection: CGFloat = 1
    private var hopStarted = false
    private var hopDownDirection: CGFloat?
    private var homePlanned = false
    private var homeLeapDirection: CGFloat?

    /// A point on another display that the current walk is heading for.
    private var travelTarget: CGPoint?
    /// Chance a walk heads over to a neighbouring display when one is reachable.
    public var crossScreenChance: CGFloat = 0.25
    /// While set, walks and zoomies stay within `radius` of `center` (x) and don't leave for another display.
    public var leash: (center: CGFloat, radius: CGFloat)?
    /// Feet x that `peek` walks to: the end of the floor next to the screen edge it hides behind. Set by the caller.
    public var peekStandX: CGFloat?
    /// Feet x that `arrive` runs on to after coming in from the screen edge. Set by the caller.
    public var arriveX: CGFloat?
    /// Where `together` goes to, on foot or running, and which way it looks once it's there.
    private var meeting: (x: CGFloat, facingRight: Bool, running: Bool)?
    /// It's there.
    public private(set) var isAtMeeting = false

    public init(rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.rng = rng
    }

    /// This walk goes there and nowhere else. Call it once `walk` has begun.
    public func stroll(to x: CGFloat) {
        targetX = x
        travelTarget = nil
    }

    /// Off to its place for whatever it does with the other pet next. Call it while `together` is going on.
    public func meet(at x: CGFloat, facingRight: Bool, running: Bool) {
        meeting = (x, facingRight, running)
        isAtMeeting = false
    }

    private func random() -> CGFloat {
        CGFloat(Double(rng.next() >> 11) / Double(1 << 53))
    }

    public func begin(_ b: Behavior, body: Body, world: World, cursor: CGPoint) {
        targetX = nil
        hopStarted = false
        hopDownDirection = nil
        travelTarget = nil
        homePlanned = false
        homeLeapDirection = nil
        carryingBall = false
        ballPhase = .chasing
        hugged = 0
        brought = 0
        isVisiting = false
        stillSteps = 0
        breather = nil
        meeting = nil
        isAtMeeting = false
        // Done floating about: it comes down gently, it isn't being dropped.
        if body.mode == .roaming && b != .chaseMe && b != .ballChase && b != .askCare { body.stopRoaming(gently: true) }
        body.stop()
        let segment = body.standingOn ?? world.segment(under: body.position)
        switch b {
        case .walk:
            if let s = segment {
                var lo = s.minX + 20, hi = max(lo, s.maxX - 20)
                if let l = leash {
                    lo = max(lo, l.center - l.radius)
                    hi = max(lo, min(hi, l.center + l.radius))
                }
                targetX = lo + random() * (hi - lo)
                // Now and then it wanders over to the next display.
                if leash == nil, random() < crossScreenChance {
                    if let next = neighborFloor(of: s, body: body, world: world) {
                        targetX = next.minX + 40 + random() * max(0, next.width - 80)
                    } else if let here = world.display(at: body.position),
                              let link = world.stacks.first(where: { $0.lower == here || $0.upper == here }),
                              let floor = world.ground(of: link.lower == here ? link.upper : link.lower) {
                        // A display above or below: go and visit it.
                        travelTarget = CGPoint(x: floor.minX + 40 + random() * max(0, floor.width - 80), y: floor.y)
                    }
                }
            }
        case .greet:
            body.face(toward: cursor.x)
        case .zoomies:
            zoomDirection = random() < 0.5 ? -1 : 1
        case .chaseMe, .ballChase, .askCare:
            body.startRoaming()
        case .hopToWindow:
            let options = world.reachableSegments(from: body.position,
                                                  maxJumpUp: body.config.maxJumpUp,
                                                  maxJumpAcross: body.config.maxJumpAcross)
                .prefix(3)
            guard !options.isEmpty else { return }
            let pick = options[options.startIndex + Int(random() * CGFloat(options.count)) % options.count]
            if let s = segment, pick.y < s.y {
                // Going down: walk to the edge on the side where the lower segment continues, then leap.
                let sides: [(dir: CGFloat, edge: CGFloat, landX: CGFloat)] = [(-1, s.minX, s.minX - 40), (1, s.maxX, s.maxX + 40)]
                guard let side = sides
                    .filter({ pick.contains(x: $0.landX) })
                    .min(by: { abs($0.edge - body.position.x) < abs($1.edge - body.position.x) })
                else { return }
                hopDownDirection = side.dir
                targetX = side.edge
            } else {
                let x = min(max(body.position.x, pick.minX + 30), pick.maxX - 30)
                body.jump(to: CGPoint(x: x, y: pick.y))
            }
            hopStarted = true
        default:
            break
        }
    }

    public func step(_ b: Behavior, body: Body, world: World, cursor: CGPoint) -> Bool {
        if b == .chaseMe {
            follow(cursor, body: body, world: world)
            return false
        }
        if b == .askCare {
            stepVisit(body: body, world: world, cursor: cursor)
            return false
        }
        if b == .ballChase { return stepBallChase(body: body, world: world, cursor: cursor) }
        if b == .hopToWindow {
            guard hopStarted else { return true }
            if let dir = hopDownDirection, body.mode == .grounded, let target = targetX {
                if abs(target - body.position.x) < 4 {
                    body.leap(direction: dir)
                    hopDownDirection = nil
                } else {
                    body.walk(direction: target - body.position.x, speed: body.config.walkSpeed * 1.5)
                }
            }
            return false
        }
        guard body.mode == .grounded else { return false }
        switch b {
        case .peek:
            // Walks up to the edge; once there the caller hides it. It never finishes by itself.
            guard let x = peekStandX else { return true }
            let dx = x - body.position.x
            if abs(dx) < 1 { body.stop() } else { body.walk(direction: dx, speed: body.config.walkSpeed) }
            return false
        case .arrive:
            guard let x = arriveX else { return true }
            let dx = x - body.position.x
            if abs(dx) < 4 {
                body.stop()
                arriveX = nil
                return true
            }
            body.walk(direction: dx, speed: body.config.runSpeed)
            return false
        case .goHome:
            return stepHome(body: body, world: world)
        case .together:
            guard let m = meeting, !isAtMeeting else {
                body.stop()
                return false
            }
            let x = body.standingOn?.clampX(m.x) ?? m.x
            if m.running, abs(x - body.position.x) > 5 {
                body.walk(direction: x - body.position.x, speed: body.config.runSpeed)
            } else if m.running || body.walk(to: x, speed: body.config.walkSpeed) {
                body.stop()
                body.face(right: m.facingRight)
                isAtMeeting = true
            }
            return false
        case .walk, .fetch:
            if b == .walk, let t = travelTarget {
                if travel(toward: t, body: body, world: world) { return false }
                travelTarget = nil
                targetX = t.x
            }
            guard let requested = targetX else { return b == .walk }
            var target = body.standingOn?.clampX(requested) ?? requested
            // A target on the next display: keep walking into the edge and let the body cross over.
            if let s = body.standingOn, !s.contains(x: requested),
               world.crossing(from: s, direction: requested - body.position.x, maxJumpUp: body.config.maxJumpUp) != nil {
                target = requested
            }
            let dx = target - body.position.x
            if abs(dx) < 4 {
                body.stop()
                return true
            }
            let speed = b == .walk ? body.config.walkSpeed * speedScale : body.config.runSpeed
            body.walk(direction: dx, speed: speed)
        case .zoomies:
            // Kept near where it was put down: turn back at the end of the leash.
            if let l = leash, (body.position.x - l.center) * zoomDirection > l.radius { zoomDirection = -zoomDirection }
            body.walk(direction: zoomDirection, speed: body.config.runSpeed * 1.2)
        case .chaseCursor:
            let dx = cursor.x - body.position.x
            if let rested = breather {
                breather = rested + 1
                let away = abs(dx) > Self.chaseAgainDistance || world.display(at: cursor) != world.display(at: body.position)
                guard away, rested >= Self.breatherSteps else {
                    body.stop()
                    body.face(toward: cursor.x)
                    return false
                }
            }
            if travel(toward: cursor, body: body, world: world) { return false }
            let segment = body.standingOn ?? world.segment(under: body.position)
            let across = segment.map {
                !$0.contains(x: cursor.x)
                    && world.crossing(from: $0, direction: dx, maxJumpUp: body.config.maxJumpUp) != nil
            } ?? false
            if let s = segment, s.contains(x: cursor.x) || across, abs(dx) > Self.caughtDistance {
                breather = nil
                body.walk(direction: dx, speed: body.config.runSpeed)
            } else {
                breather = breather ?? 0
                body.stop()
                body.face(toward: cursor.x)
            }
        default:
            body.stop()
        }
        return false
    }

    public func handle(_ event: BodyEvent, behavior: Behavior, body: Body) -> Bool {
        switch (behavior, event) {
        case (.zoomies, .hitEdge):
            zoomDirection = -zoomDirection
            // Body stops at an edge. Restore the reversed run before this tick chooses its animation.
            body.walk(direction: zoomDirection, speed: body.config.runSpeed * 1.2)
            return false
        case (.walk, .hitEdge), (.arrive, .hitEdge):
            return true
        case (.hopToWindow, .landed):
            return true
        case (.ballChase, .landed):
            return ballPhase == .dropping
        case (.goHome, .landed):
            homePlanned = false
            return false
        case (.goHome, .hitEdge):
            if let dir = homeLeapDirection {
                body.leap(direction: dir)
                homeLeapDirection = nil
            }
            return false
        case (.hopToWindow, .hitEdge):
            if let dir = hopDownDirection {
                body.leap(direction: dir)
                hopDownDirection = nil
            }
            return false
        default:
            return false
        }
    }

    /// Walks (runs if far) to `home`. From another floor it leaps off the edge facing home,
    /// or jumps up if home is higher and in range, then re-plans after landing.
    /// Heads for a point on another display: across a side seam it just walks (the body crosses),
    /// between stacked displays it goes to the overlap and leaps up or hops down.
    /// Returns false when the target is on this display or there's no way there.
    func travel(toward target: CGPoint, body: Body, world: World) -> Bool {
        guard body.mode == .grounded, let s = body.standingOn ?? world.segment(under: body.position),
              let here = world.display(at: body.position), let there = world.display(at: target), here != there else { return false }
        let dx = target.x - body.position.x
        if !s.contains(x: target.x), world.crossing(from: s, direction: dx, maxJumpUp: body.config.maxJumpUp) != nil {
            body.walk(direction: dx, speed: body.config.runSpeed)
            return true
        }
        let up = world.stacks.first { $0.lower == here && $0.upper == there }
        let down = world.stacks.first { $0.upper == here && $0.lower == there }
        guard let link = up ?? down else { return false }
        let lo = max(s.minX, link.minX + 60), hi = min(s.maxX, link.maxX - 60)
        guard lo <= hi else { return false }
        let x = min(max(body.position.x, lo), hi)
        if abs(x - body.position.x) > 4 {
            body.walk(direction: x - body.position.x, speed: body.config.runSpeed)
            return true
        }
        if up != nil {
            guard let floor = world.ground(of: there) else { return false }
            body.jump(to: CGPoint(x: floor.clampX(x), y: floor.y))
        } else {
            body.face(right: dx >= 0)
            body.dropThrough()
        }
        return true
    }

    /// A floor on a neighbouring display reachable from `s`, picked at random.
    private func neighborFloor(of s: FloorSegment, body: Body, world: World) -> FloorSegment? {
        let dirs: [CGFloat] = random() < 0.5 ? [1, -1] : [-1, 1]
        for d in dirs where world.crossing(from: s, direction: d, maxJumpUp: body.config.maxJumpUp) != nil {
            let edge = d > 0 ? s.maxX : s.minX
            return world.segments.first {
                guard case .ground = $0.kind, $0 != s else { return false }
                return abs((d > 0 ? $0.minX : $0.maxX) - edge) <= 2
            }
        }
        return nil
    }

    private func stepHome(body: Body, world: World) -> Bool {
        guard let home else { return true }
        guard let s = body.standingOn ?? world.segment(under: body.position) else { return false }
        if travel(toward: home, body: body, world: world) { return false }
        // Home is on another display: head that way and cross at the seam.
        if !s.contains(x: home.x),
           world.crossing(from: s, direction: home.x - body.position.x, maxJumpUp: body.config.maxJumpUp) != nil {
            body.walk(direction: home.x - body.position.x, speed: body.config.runSpeed)
            return false
        }
        if s.contains(x: home.x) && abs(s.y - home.y) <= 2 {
            let dx = home.x - body.position.x
            if abs(dx) < 4 {
                body.stop()
                return true
            }
            body.walk(direction: dx, speed: abs(dx) > 300 ? body.config.runSpeed : body.config.walkSpeed)
            return false
        }
        if home.y > s.y + 2 {
            guard let hs = world.segment(under: home), home.y - s.y <= body.config.maxJumpUp else { return true }
            let gap = hs.clampX(body.position.x) - body.position.x
            if abs(gap) > body.config.maxJumpAcross {
                let x = s.clampX(hs.clampX(body.position.x))
                guard abs(hs.clampX(x) - x) <= body.config.maxJumpAcross else { return true }
                body.walk(direction: gap, speed: body.config.runSpeed)
                return false
            }
            body.jump(to: CGPoint(x: min(max(body.position.x, hs.minX + 30), hs.maxX - 30), y: home.y))
            return false
        }
        if !homePlanned {
            homePlanned = true
            if home.x < s.minX {
                homeLeapDirection = -1
            } else if home.x > s.maxX {
                homeLeapDirection = 1
            } else {
                homeLeapDirection = body.position.x - s.minX <= s.maxX - body.position.x ? -1 : 1
            }
        }
        if let dir = homeLeapDirection {
            let edge = dir < 0 ? s.minX : s.maxX
            if abs(edge - body.position.x) < 4 {
                body.leap(direction: dir)
                homeLeapDirection = nil
            } else {
                body.walk(direction: edge - body.position.x, speed: body.config.runSpeed)
            }
        }
        return false
    }

    /// Comes over to the cursor and waits there for an answer. You're working, so it doesn't run after every move of
    /// the mouse: it comes along only once the cursor has gone far away and stopped there.
    private func stepVisit(body: Body, world: World, cursor: CGPoint) {
        stillSteps = cursor == lastCursor ? stillSteps + 1 : 0
        lastCursor = cursor
        if isVisiting {
            body.hover()
            body.face(toward: cursor.x)
            let far = hypot(cursor.x - body.position.x, cursor.y - body.position.y) > visitReach
            if far && stillSteps >= Self.stoppedSteps { isVisiting = false }
        } else {
            isVisiting = follow(cursor, body: body, world: world)
        }
    }

    /// Runs after the cursor (clamped to the screens) and waits facing it once within `followDistance`.
    /// True while it's there.
    @discardableResult
    private func follow(_ cursor: CGPoint, body: Body, world: World) -> Bool {
        guard body.mode == .roaming else { return false }
        let area = world.roamingScreens(headroom: body.config.roamHeadroom)
        let goal = nearestPoint(to: cursor, in: area)
        // Cursor on a display above or below: go through the corridor between them.
        let target = world.roamWaypoint(from: body.position, to: goal, headroom: body.config.roamHeadroom)
        // It glides on a little after it stops, and still has to stay clear of the cursor.
        if target == goal && hypot(target.x - body.position.x, target.y - body.position.y) < followDistance + body.glide {
            body.hover()
            body.face(toward: cursor.x)
            return true
        }
        body.roam(toward: target, speed: body.config.runSpeed)
        return false
    }

    /// Chase the ball (mouth 30pt above the feet), hug it, then come down with it right there, to play where it was
    /// caught. One you threw it brings back to you first. Returns true when the ball is gone before the catch.
    private func stepBallChase(body: Body, world: World, cursor: CGPoint) -> Bool {
        switch ballPhase {
        case .chasing:
            guard body.mode == .roaming else { return false }
            guard let ball = ballPosition else { return true }
            let mouth = CGPoint(x: body.position.x, y: body.position.y + 30)
            if ballState == .inYourHand {
                follow(cursor, body: body, world: world)        // it can hardly wait
            } else if ballState == .offered {
                body.hover()
                body.face(toward: ball.x)
            } else if ballState == .loose && hypot(ball.x - mouth.x, ball.y - mouth.y) <= catchRadius {
                ballPhase = .holding
                carryingBall = true
                onBallCaught?()
            } else {
                let goal = nearestPoint(to: CGPoint(x: ball.x, y: ball.y - 30),
                                        in: world.roamingScreens(headroom: body.config.roamHeadroom))
                body.roam(toward: world.roamWaypoint(from: body.position, to: goal, headroom: body.config.roamHeadroom),
                          speed: body.config.runSpeed)
            }
        case .holding:
            body.hover()
            hugged += 1
            guard hugged > (bringsBallBack ? Self.hugSteps / 3 : Self.hugSteps) else { return false }
            if bringsBallBack {
                ballPhase = .bringing
                brought = 0
            } else {
                body.stopRoaming(gently: true)
                ballPhase = .dropping
            }
        case .bringing:
            brought += 1
            guard follow(cursor, body: body, world: world) || brought > Self.bringSteps else { return false }
            body.hover()
            carryingBall = false
            hugged = 0
            ballPhase = .chasing
            onBallOffered?()
        case .dropping:
            break
        }
        return false
    }
}
