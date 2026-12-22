#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

enum Effects {
    /// Doodle icon that drifts up from above the pet, or from `point`, and fades out. Falls back to `fallback` text.
    static func floatDoodle(_ name: String, fallback: String, on node: SKNode, height: CGFloat,
                            from point: CGPoint? = nil, count: Int = 1, size: CGFloat = 24) {
        let texture = Doodles.texture(name)
        var wait = 0.0
        for _ in 0..<count {
            let puff: SKNode
            if let texture {
                puff = SKSpriteNode(texture: texture, size: CGSize(width: size, height: size))
            } else {
                let label = SKLabelNode(text: fallback)
                label.fontSize = 18
                label.verticalAlignmentMode = .center
                puff = label
            }
            puff.position = point ?? CGPoint(x: CGFloat.random(in: -18...18), y: height + size / 2)
            drift(puff, on: node, after: wait)
            wait += .random(in: 0.08...0.26)
        }
    }

    /// Pops up small, rises fast and then slower, swaying as it goes. No two take the same way up.
    static func drift(_ puff: SKNode, on node: SKNode, after wait: TimeInterval = 0) {
        let start = puff.position, life = Double.random(in: 1.1...1.5)
        let rise = CGFloat.random(in: 34...50), full = CGFloat.random(in: 0.8...1.1)
        let sway = CGFloat.random(in: 3...7) * (Bool.random() ? 1 : -1), waves = CGFloat.random(in: 0.7...1.2)
        puff.alpha = 0
        puff.zPosition = 40
        node.addChild(puff)
        let float = SKAction.customAction(withDuration: life) { puff, elapsed in
            let t = min(1, elapsed / CGFloat(life)), swing = sin(t * waves * 2 * .pi)
            puff.position = CGPoint(x: start.x + sway * swing, y: start.y + rise * (1 - (1 - t) * (1 - t)))
            puff.zRotation = -swing * sway * 0.025
            puff.setScale(full * (0.5 + 0.5 * min(1, t / 0.18)))
            puff.alpha = min(1, t / 0.1) * min(1, (1 - t) / 0.45)
        }
        puff.run(.sequence([.wait(forDuration: wait), float, .removeFromParent()]))
    }

    /// Moves a caught ball, a child of the pet, to where the pet's drawn one appears. True once that one has taken over.
    static func hand(_ ball: SKNode, to pet: AnimationBackend, facingRight: Bool, dt: TimeInterval) -> Bool {
        guard let held = pet.ball?.held, !pet.drawsBall else {
            ball.removeFromParent()
            return true
        }
        let k = min(1, CGFloat(dt) * 12), x = facingRight ? held.x : -held.x
        ball.position.x += (x - ball.position.x) * k
        ball.position.y += (held.y - ball.position.y) * k
        // The drawn one has its stripe the right way up, so it rolls on to that.
        ball.xScale = facingRight ? 1 : -1
        ball.zRotation -= ball.zRotation.remainder(dividingBy: 2 * .pi) * k
        return false
    }

    static func makeBall(_ art: BallArt?) -> SKNode {
        if let art { return SKSpriteNode(texture: art.texture, size: art.size) }
        let ball = SKShapeNode(circleOfRadius: 7)
        ball.fillColor = .systemRed
        ball.strokeColor = .white
        ball.lineWidth = 1.5
        return ball
    }
}
#endif
