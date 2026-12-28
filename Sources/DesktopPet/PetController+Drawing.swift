#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// Which pose it shows, and how big.
extension PetController {
    static func physicalScales() -> [CGFloat] {
        let screens = NSScreen.screens
        let mmPerPoint: [CGFloat?] = screens.map { s in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let mm = CGDisplayScreenSize(n.uint32Value).width
            return mm > 0 && s.frame.width > 0 ? mm / s.frame.width : nil
        }
        let builtIn = screens.indices.first { i in
            (screens[i].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                .map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false
        }
        guard let ref = mmPerPoint[builtIn ?? 0] ?? mmPerPoint.compactMap({ $0 }).min() else {
            return screens.map { _ in 1 }
        }
        return mmPerPoint.map { $0.map { min(1.25, max(0.6, ref / $0)) } ?? 1 }
    }

    /// Logs the details whenever the pet is drawn far bigger or smaller than its normal size, so a size glitch
    /// can be traced from ~/Library/Logs/DesktopPet/transitions.log. At most once a second.
    func checkSpriteSize() {
        let sprite = backend.spriteNode
        // It squashes and stretches a little, so only a real jump in size counts.
        let h = abs(sprite.size.height)
        let normal = backend.expectedSpriteSize.height
        guard normal > 0, h > normal * 1.6 || h < normal * 0.4 else { return }
        let now = CACurrentMediaTime()
        guard now - lastSizeLog > 1 else { return }
        lastSizeLog = now
        let t = sprite.texture?.size() ?? .zero
        TransitionLog.append("SIZE \(Int(h))pt vs \(Int(normal)) state=\(playback.currentState?.rawValue ?? "nil") "
            + "target=\(playback.transitionTarget?.rawValue ?? "-") behavior=\(brain.current.rawValue) mode=\(body.mode) "
            + "texture=\(Int(t.width))x\(Int(t.height)) size=\(Int(sprite.size.width))x\(Int(sprite.size.height)) "
            + "xs=\(sprite.xScale) ys=\(sprite.yScale) node=\(backend.node.xScale) at \(Int(body.position.x)),\(Int(body.position.y)) "
            + "lastSet=[\(backend.lastSetSize)]")
    }

    /// How fast the legs go for how fast it's moving, next to the speed the art was drawn for.
    var pace: Double {
        switch playback.currentState {
        case .walk: return min(1.5, max(0.5, abs(body.groundSpeed) / body.config.walkSpeed))
        case .run where body.mode == .grounded: return min(1.3, max(0.6, abs(body.groundSpeed) / body.config.runSpeed))
        case .roam: return min(1.1, max(0.6, hypot(body.flight.dx, body.flight.dy) / body.config.runSpeed))
        default: return 1
        }
    }

    /// About where its eyes are on screen.
    var eyes: CGPoint { CGPoint(x: body.position.x, y: body.position.y + 48 * drawScale) }

    func updateDrawScale(dt: TimeInterval) {
        let target = (world.display(at: body.position) ?? enteringScreen).flatMap { displayScales.indices.contains($0) ? displayScales[$0] : nil } ?? 1
        drawScale += (target - drawScale) * min(1, CGFloat(dt) * 5)
        if abs(drawScale - target) < 0.002 { drawScale = target }
        if backend.node.xScale != drawScale { backend.node.setScale(drawScale) }
    }

    /// The draw scale the pet will have on display `i` (it eases there; see `updateDrawScale`).
    func targetScale(on i: Int) -> CGFloat {
        displayScales.indices.contains(i) ? displayScales[i] : 1
    }

    /// How far below its feet the floor it would land on is, in the pet's own (unscaled) points. Nil when there's
    /// nothing under it to cast a shadow on, or it's holding on to an edge.
    var shadowDrop: CGFloat? {
        switch body.mode {
        case .clinging, .peeking: return nil
        case .grounded, .entering: return 0
        case .airborne, .roaming, .held:
            let p = body.position
            guard let floor = world.segments.filter({ $0.contains(x: p.x) && $0.y <= p.y + 1 }).max(by: { $0.y < $1.y }),
                  world.display(at: CGPoint(x: p.x, y: floor.y + 1)) == world.display(at: p) else { return nil }
            return max(0, p.y - floor.y) / max(drawScale, 0.01)
        }
    }

    func updateAnimation() {
        var state = peek?.animState ?? body.cling?.animState
            ?? animState(for: brain.current, mode: body.mode, isMoving: body.isMoving,
                         isRunning: body.isRunning, carrying: executor.carryingBall)
        if (body.mode == .grounded || body.mode == .roaming), brain.current == .askCare && !body.isMoving {
            state = mind.askingFor == .thirst ? .thirsty : .beg   // asking nicely
        }
        if body.mode == .grounded, !body.isMoving, brain.current == .trick, let attempt = mind.attempt { state = attempt.pose }
        if body.mode == .grounded, brain.current == .together, executor.isAtMeeting, let stagePose { state = stagePose }
        if state == .watch, sharesTV { state = .watchAlong }
        // All the way over, not only once it's there. On its feet it walks over first, though: happy is a pose.
        // It can't yawn and fly, so that waits until it's there.
        if body.mode == .grounded || body.mode == .roaming, let face = mind.face,
           face == .yawn ? executor.isVisiting : face != .happy || body.mode == .roaming || !body.isMoving { state = face }
        // Coming down after floating by the cursor is something it does, not a fall: no flailing. A ball it caught
        // stays in its arms all the way.
        if body.isFloatingDown { state = executor.carryingBall ? .holdBall : ignoredFloat ? .roam : .happy }
        if body.mode == .grounded && brain.current == .beg && needs.state.thirst < needs.state.hunger { state = .thirsty }
        // The last two seconds of a drink are the happy "ahh".
        if (state == .eat && brain.current == .eat) || (state == .drink && brain.remaining >= Self.refreshedSeconds) {
            state = Self.bowl(state, progress: mealProgress(for: state))
        } else {
            mealStart = nil
        }
        if state.base == .drink && brain.remaining < Self.refreshedSeconds {
            state = .refreshed
            if !saidRefreshed {
                saidRefreshed = true
                say(mood: "refreshed")
            }
        }
        playback.update(state, mode: body.mode, for: brain.current)
    }
}
#endif
