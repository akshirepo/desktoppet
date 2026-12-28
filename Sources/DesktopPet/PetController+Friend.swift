#if canImport(AppKit)
import AppKit
import CorgiCore

/// Its part in what it does with the other pet. `Duo` directs, this acts.
extension PetController {
    /// What the other one can tell about it.
    func asOne(at now: CFTimeInterval) -> Duo.One {
        let grounded = body.mode == .grounded
        var one = Duo.One(behavior: brain.current, x: body.position.x, floor: grounded ? body.standingOn : nil)
        let senses = senses(at: now), up = mind.isUpForIt(senses)
        one.facingRight = body.facingRight
        one.isAtEase = up.quiet
        one.isFree = up.lively && senses.idleSeconds < 120
        one.isMoving = body.isMoving
        one.isThere = grounded && brain.current == .together && executor.isAtMeeting
        let isShown = playback.transitionTarget == nil && stagePose != nil && playback.currentState == stagePose
        one.isReady = isShown && backend.isWaiting && nextPose.map { backend.prepare([.state($0)]) } ?? false
        one.isDone = isShown && backend.isPlayedOut
        one.energy = needs.state.energy
        one.scale = drawScale
        if let nose = backend.meeting(in: .nuzzle) { (one.nose, one.touch) = (nose.at.x * drawScale, nose.after) }
        if let ball = backend.meeting(in: .pass) { (one.foot, one.contact) = (ball.at.x * drawScale, ball.after) }
        return one
    }

    /// The scenes it has the art for.
    var scenes: Set<Duo.Scene> {
        Set(Duo.Scene.allCases.filter { scene in
            let needed: [AnimState]
            switch scene {
            case .nuzzle: needed = [.ready, .nuzzle]
            case .pass: needed = [.ready, .pass]
            case .watchTV: needed = [.watchAlong]
            default: needed = []
            }
            return needed.allSatisfy(backend.available.contains)
        })
    }

    func take(_ b: Behavior, for seconds: TimeInterval) {
        brain.interrupt(with: b, duration: seconds)
        beginBehavior(b)
    }

    func meet(at x: CGFloat, facingRight: Bool, running: Bool, then pose: AnimState?) {
        if brain.current == .together { brain.extend(to: Self.longestScene) } else { take(.together, for: Self.longestScene) }
        stagePose = pose
        // On its way already, so it can turn round the moment it's there.
        if let pose { backend.prepare([.state(pose)]) }
        executor.meet(at: x, facingRight: facingRight, running: running)
    }
    /// It's told when it's over. This is for if it never is.
    private static let longestScene: TimeInterval = 60

    func strike(_ pose: AnimState) {
        guard brain.current == .together else { return }
        stagePose = pose
        brain.extend(to: Self.longestScene)
    }

    func getSet(for next: AnimState?) {
        nextPose = next
        backend.holdStill(next != nil)
        if let next { backend.prepare([.state(next)]) }
    }

    func stepAside(to x: CGFloat) {
        take(.walk, for: 20)
        executor.stroll(to: x)
    }

    /// The other one just did that. It has a go as well, if it's up to it.
    func copy(_ trick: Trick) {
        if needs.level >= trick.level { ask(for: trick) }
    }

    /// You want them to do something together: it comes out from behind the edge, off the window or down from your cursor.
    func comeDown() {
        guard !dragging, pressPoint == nil else { return }
        mind.wake()
        mind.gotAttention()
        if peek != nil { endPeek(reason: "off to the other one") }
        if chaseMe { setChaseMe(false) } else if body.mode == .clinging { take(.goHome, for: 30) }
    }

    func heartsForTheOther() {
        let face = CGPoint(x: (body.facingRight ? 1 : -1) * backend.size.width * 0.22, y: backend.size.height * 0.95)
        for _ in 0..<2 { Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, from: face) }
    }

    func tagged() {
        Effects.floatDoodle("exclamation", fallback: "❗", on: backend.node, height: backend.size.height)
    }
}
#endif
