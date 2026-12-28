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

    /// Strong enough to show on a light desktop as well as a dark one.
    private static let rockets: [NSColor] = [
        .init(red: 0.98, green: 0.27, blue: 0.42, alpha: 1), .init(red: 1, green: 0.68, blue: 0.1, alpha: 1),
        .init(red: 0.2, green: 0.56, blue: 0.98, alpha: 1), .init(red: 0.2, green: 0.74, blue: 0.42, alpha: 1),
        .init(red: 0.64, green: 0.36, blue: 0.96, alpha: 1), .init(red: 1, green: 0.45, blue: 0.16, alpha: 1),
    ]
    /// One pixel of a firework.
    private static let spark = CGSize(width: 4, height: 4)

    /// A few seconds of fireworks above the pet, more of them on the side it has room on (`leaning` 1 is right).
    static func fireworks(on node: SKNode, height: CGFloat, leaning side: CGFloat, count: Int = 8) {
        var wait = 0.2
        for i in 0..<count {
            let color = rockets[i % rockets.count]
            let up = CGPoint(x: side * 45 + .random(in: -95...95), y: height + .random(in: 45...125))
            let rocket = SKSpriteNode(color: color, size: spark)
            rocket.position = CGPoint(x: up.x * 0.55, y: height * 0.5)
            rocket.zPosition = 30
            rocket.alpha = 0
            node.addChild(rocket)
            let climb = SKAction.move(to: up, duration: 0.5)
            climb.timingMode = .easeOut
            rocket.run(.sequence([.wait(forDuration: wait), .fadeIn(withDuration: 0.05), climb,
                                  .run { [weak node] in if let node { burst(color, at: up, on: node) } }, .removeFromParent()]))
            wait += i == count - 3 ? 0.7 : .random(in: 0.3...0.6)        // the last two go up together after a pause
        }
    }

    /// A flash and two rings of streaks that fly out, hang and fall, on whole pixels like the pet itself.
    private static func burst(_ color: NSColor, at middle: CGPoint, on node: SKNode) {
        let size = CGFloat.random(in: 38...54), turn = CGFloat.random(in: 0...1)
        let other = rockets.randomElement() ?? color
        for i in 0..<14 { streak(color, from: middle, angle: (CGFloat(i) + turn) / 14, reach: size, tail: 4, on: node) }
        for i in 0..<8 { streak(other, from: middle, angle: (CGFloat(i) + turn / 2) / 8, reach: size * 0.5, tail: 2, on: node) }
        let flash = SKSpriteNode(color: .white, size: CGSize(width: 12, height: 12))
        flash.position = middle
        flash.zPosition = 31
        node.addChild(flash)
        flash.run(.sequence([.group([.scale(to: 0.3, duration: 0.22), .fadeOut(withDuration: 0.22)]), .removeFromParent()]))
    }

    /// One ray of a burst (`angle` 0 to 1 is all the way round): a head, and a tail of smaller dots on the way it came.
    private static func streak(_ color: NSColor, from middle: CGPoint, angle: CGFloat, reach: CGFloat, tail: Int, on node: SKNode) {
        let far = reach * .random(in: 0.88...1.08), life = Double.random(in: 1.1...1.5), way = angle * 2 * .pi
        for k in 0..<tail {
            let late = CGFloat(k) * 0.05, dot = SKSpriteNode(color: color, size: k == 0 ? spark : CGSize(width: 2, height: 2))
            dot.position = middle
            dot.zPosition = 30
            node.addChild(dot)
            dot.run(.sequence([.customAction(withDuration: life) { dot, elapsed in
                let t = max(0, min(1, elapsed / CGFloat(life)) - late), out = 1 - pow(1 - t, 3)
                let x = middle.x + cos(way) * far * out, y = middle.y + sin(way) * far * out - 26 * t * t
                dot.position = CGPoint(x: (x / 2).rounded() * 2, y: (y / 2).rounded() * 2)
                dot.alpha = t < 0.6 ? 1 - CGFloat(k) * 0.18 : max(0, 1 - (t - 0.6) / 0.35)
            }, .removeFromParent()]))
        }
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

    /// It bursts, and it's gone.
    static func pop(_ ball: SKNode) {
        guard let scene = ball.parent else { return }
        let pop: SKNode = Doodles.texture("starburst").map { SKSpriteNode(texture: $0, size: CGSize(width: 30, height: 30)) }
            ?? { let l = SKLabelNode(text: "💥"); l.fontSize = 22; return l }()
        pop.position = ball.position
        scene.addChild(pop)
        pop.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
        ball.removeFromParent()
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
