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
        ball = b
        sounds.play(.ballBounce)
        let node = Effects.makeBall(backend.ball)
        ballNode = node
        overlays.place(node, global: b.position)
        executor.ballPosition = b.position
        executor.ballJustThrown = true
        mind.boredom.playedAlone()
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
        if executor.ballJustThrown && !b.justThrown {
            executor.ballJustThrown = false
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
        executor.ballPosition = nil
    }
}
#endif
