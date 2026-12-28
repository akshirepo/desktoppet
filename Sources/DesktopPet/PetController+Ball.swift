#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// The ball it chases.
extension PetController {
    var ballArea: [CGRect] {
        Ball.area(for: world.screens, reachableFrom: world.roamingScreens(headroom: body.config.roamHeadroom))
    }

    func spawnBall() {
        endBall()
        let b = Ball(start: CGPoint(x: body.position.x, y: body.position.y + 60), screens: world.screens,
                     toss: CGVector(dx: body.facingRight ? 150 : -150, dy: 420))
        b.setArea(ballArea)
        sounds.play(.ballBounce)
        put(b)
        mind.boredom.playedAlone()
    }

    private func put(_ b: Ball) {
        ball = b
        let node = Effects.makeBall(backend.ball)
        node.setScale(drawScale)
        ballNode = node
        overlays.place(node, global: b.position)
        executor.ballPosition = b.position
        executor.ballState = b.state
    }

    // MARK: Yours to throw

    /// The cursor is on the ball, or near enough: it's small and it moves.
    func isOnBall(_ p: CGPoint) -> Bool {
        guard let b = ball else { return false }
        return hypot(p.x - b.position.x, p.y - b.position.y) < 26 * max(drawScale, 0.8)
    }

    func takeBall(at p: CGPoint) {
        guard let b = ball else { return }
        holdsBall = true
        hand = HandSpeed()
        hand.moved(to: p, at: CACurrentMediaTime())
        b.hold(at: p)
        mind.gotAttention()
        brain.extend(to: 60)
        sounds.play(.pickup)
    }

    func throwBall() {
        holdsBall = false
        guard let b = ball else { return }
        b.letGo(hand: hand.velocity(at: CACurrentMediaTime()))
        mind.gotAttention()
        brain.extend(to: 40)
        sounds.play(.ballBounce)
    }

    /// It's back with the ball you threw, and lets go of it in front of you.
    func offerBall() {
        let ahead: CGFloat = body.facingRight ? 1 : -1, s = drawScale
        let from = CGPoint(x: body.position.x + ahead * 14 * s, y: body.position.y + 34 * s)
        put(Ball(offeredFrom: from, to: CGPoint(x: body.position.x + ahead * 66 * s, y: body.position.y + 58 * s), area: ballArea))
        brain.extend(to: 40)
        if CACurrentMediaTime() - lastLine > 12 { say(mood: "again") }
    }

    /// The executor reached the ball: +25 happiness, and the ball goes to its hooves or mouth, where the drawn one
    /// takes over.
    func ballCaught() {
        needs.play()
        sounds.play(.ballCatch)
        Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 3)
        if let node = ballNode, let at = ball?.position {
            node.removeFromParent()
            node.position = CGPoint(x: (at.x - body.position.x) / drawScale, y: (at.y - body.position.y) / drawScale)
            node.setScale(1)     // it's drawn at the pet's scale now
            node.zPosition = 20
            backend.node.addChild(node)
        }
        ball = nil
        executor.ballPosition = nil
    }

    /// The ball goes on to its hooves until the drawn one is there.
    func stepCaughtBall(dt: TimeInterval) {
        guard ball == nil, let node = ballNode else { return }
        if Effects.hand(node, to: backend, facingRight: body.facingRight, dt: dt) { ballNode = nil }
    }

    func stepBall(dt: TimeInterval) {
        guard let b = ball else { return }
        b.step(dt: dt)
        if b.popped {
            sounds.play(.ballPop)
            if let node = ballNode, let scene = node.parent {
                let pop: SKNode = Doodles.texture("starburst").map { SKSpriteNode(texture: $0, size: CGSize(width: 30, height: 30)) }
                    ?? { let l = SKLabelNode(text: "💥"); l.fontSize = 22; return l }()
                pop.position = node.position
                scene.addChild(pop)
                pop.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
            }
            endBall()
            return
        }
        executor.ballPosition = b.position
        executor.bringsBallBack = b.thrownByHand && needs.state.energy > brain.config.bedtimeEnergy
        let was = executor.ballState
        executor.ballState = b.state
        if was != .loose && b.state == .loose {
            backend.prepare([.bridge(Bridge.pair(.roam, .holdBall)), .state(.holdBall)])   // here it comes
        }
        if let node = ballNode {
            node.setScale(drawScale)
            overlays.place(node, global: b.position)
            node.zRotation = b.angle
        }
    }

    func endBall() {
        ballNode?.removeFromParent()
        ballNode = nil
        ball = nil
        holdsBall = false
        executor.ballPosition = nil
    }
}
#endif
