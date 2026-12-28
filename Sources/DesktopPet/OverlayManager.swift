#if canImport(AppKit)
import AppKit
import SpriteKit

/// One pet on the overlays: its node on the display it's on, and copies of it on the ones it reaches across onto.
final class PetLayer {
    let node: SKNode
    fileprivate unowned let overlays: OverlayManager
    /// Where the pet was last drawn, in screen points.
    fileprivate var petRect = CGRect.null
    /// Copies of the pet sprite shown on the other displays it overlaps, keyed by overlay.
    fileprivate var mirrors: [ObjectIdentifier: SKSpriteNode] = [:]

    fileprivate init(node: SKNode, on overlays: OverlayManager) {
        self.node = node
        self.overlays = overlays
    }

    /// Puts the pet on the overlay of the display its feet are on, or on display `screen` when given.
    func place(globalFeet p: CGPoint, screen: Int? = nil) {
        let all = overlays.overlays
        guard let target = screen.flatMap({ all.indices.contains($0) ? all[$0] : nil }) ?? overlays.overlay(at: p) else { return }
        if node.scene !== target.scene {
            node.removeFromParent()
            target.scene.addChild(node)
        }
        node.position = CGPoint(x: p.x - target.frame.minX, y: p.y - target.frame.minY)
    }

    /// While the pet straddles a seam, draws a copy of `sprite` on each other display it overlaps,
    /// so it isn't cut off at the edge of the display it belongs to.
    func mirror(_ sprite: SKSpriteNode, globalFeet p: CGPoint, scale: CGFloat = 1) {
        let f = sprite.frame                           // relative to the feet, before the pet's display scale
        let local = CGRect(x: f.minX * scale, y: f.minY * scale, width: f.width * scale, height: f.height * scale)
        let global = local.offsetBy(dx: p.x, dy: p.y)
        petRect = global
        for o in overlays.overlays {
            let id = ObjectIdentifier(o)
            let needed = o.scene !== node.scene && o.frame.intersects(global)
            guard needed else {
                mirrors[id]?.isHidden = true
                continue
            }
            let m = mirrors[id] ?? {
                let n = SKSpriteNode()
                o.scene.addChild(n)
                mirrors[id] = n
                return n
            }()
            if m.scene !== o.scene { m.removeFromParent(); o.scene.addChild(m) }
            m.isHidden = false
            m.texture = sprite.texture
            m.anchorPoint = sprite.anchorPoint
            m.zRotation = 0
            m.xScale = 1
            m.yScale = 1
            // A sprite's size already includes its own scale (it's narrower mid-turn), so take that back out first.
            m.size = CGSize(width: sprite.size.width / max(abs(sprite.xScale), 0.01) * scale,
                            height: sprite.size.height / max(abs(sprite.yScale), 0.01) * scale)
            m.xScale = sprite.xScale
            m.yScale = sprite.yScale
            m.zRotation = sprite.zRotation
            m.zPosition = node.zPosition + sprite.zPosition
            m.position = CGPoint(x: p.x - o.frame.minX + sprite.position.x * scale, y: p.y - o.frame.minY + sprite.position.y * scale)
            mirrorScreen(of: sprite, on: m, scale: scale)
        }
    }

    /// What's on its TV, which lies on top of the pet's own picture.
    private func mirrorScreen(of sprite: SKSpriteNode, on copy: SKSpriteNode, scale: CGFloat) {
        guard let screen = sprite.children.first as? SKSpriteNode, !screen.isHidden else {
            copy.children.first?.isHidden = true
            return
        }
        let there = copy.children.first as? SKSpriteNode ?? {
            let n = SKSpriteNode()
            copy.addChild(n)
            return n
        }()
        there.isHidden = false
        there.texture = screen.texture
        there.size = CGSize(width: screen.size.width * scale, height: screen.size.height * scale)
        there.position = CGPoint(x: screen.position.x * scale, y: screen.position.y * scale)
        there.zPosition = screen.zPosition
    }

    /// The copy of the pet on another display, if one is showing.
    var visibleMirror: SKSpriteNode? { mirrors.values.first { !$0.isHidden } }

    func hideMirrors() {
        mirrors.values.forEach { $0.isHidden = true }
    }

    fileprivate func takeOff() {
        mirrors.values.forEach { $0.removeFromParent() }
        mirrors = [:]
        node.removeFromParent()
    }

    fileprivate func isShown(on o: OverlayWindow) -> Bool {
        o.scene === node.scene || mirrors[ObjectIdentifier(o)]?.isHidden == false
    }

    /// On it, or about to reach onto it.
    fileprivate func isNear(_ o: OverlayWindow) -> Bool {
        !petRect.isNull && o.frame.intersects(petRect.insetBy(dx: -200, dy: -200))
    }

    /// For the debug recorder: each display's redraw rate, whether it's the one the pet is on, and where its copy of
    /// the pet is drawn (screen points) when the pet reaches across onto it.
    func debugState() -> String {
        overlays.overlays.enumerated().map { i, o in
            var s = "d\(i):" + (o.isResting ? "resting" : "\(o.skView.preferredFramesPerSecond)fps")
                + (o.scene === node.scene ? ":pet" : "")
            if let m = mirrors[ObjectIdentifier(o)], !m.isHidden {
                let f = m.frame.offsetBy(dx: o.frame.minX, dy: o.frame.minY)
                s += String(format: ":copy[%.1f,%.1f,%.1f,%.1f]x%.2f", f.minX, f.minY, f.maxX, f.maxY, m.xScale)
            }
            return s
        }.joined(separator: " ")
    }
}

/// A see-through window over each display, and the pets on them.
final class OverlayManager {
    private(set) var overlays: [OverlayWindow] = []
    private var layers: [PetLayer] = []
    weak var input: SceneInputHandler? {
        didSet { overlays.forEach { $0.scene.input = input } }
    }

    init() { rebuild() }

    func rebuild() {
        layers.forEach { $0.takeOff() }
        lastBusy = []
        overlays.forEach { $0.close() }
        overlays = NSScreen.screens.map { OverlayWindow(screen: $0) }
        overlays.forEach {
            $0.scene.input = input
            $0.orderFrontRegardless()
        }
    }

    func add(_ node: SKNode) -> PetLayer {
        let layer = PetLayer(node: node, on: self)
        layers.append(layer)
        return layer
    }

    func remove(_ layer: PetLayer) {
        layer.takeOff()
        layers.removeAll { $0 === layer }
    }

    fileprivate func overlay(at p: CGPoint) -> OverlayWindow? {
        overlays.first { $0.frame.contains(p) } ?? overlays.first { $0.frame.minX <= p.x && p.x < $0.frame.maxX } ?? overlays.first
    }

    /// Puts any node (the ball) on the overlay of the screen containing the global point `p`.
    func place(_ node: SKNode, global p: CGPoint) {
        guard let target = overlay(at: p) else { return }
        if node.scene !== target.scene {
            node.removeFromParent()
            target.scene.addChild(node)
        }
        node.position = CGPoint(x: p.x - target.frame.minX, y: p.y - target.frame.minY)
    }

    func setClickThrough(_ through: Bool) {
        for o in overlays where o.ignoresMouseEvents != through { o.ignoresMouseEvents = through }
    }

    /// When each display last had something on it, in the order of `overlays`.
    private var lastBusy: [CFTimeInterval] = []
    /// How long a display keeps what it draws with after the pet has left, so one that walks back and forth over the
    /// seam doesn't make it start over every time.
    private static let restsAfter: CFTimeInterval = 5

    /// The displays with a pet on them redraw at `fps`. The others have nothing moving on them unless a pet is half
    /// across the seam or `everywhere` is set (a ball in play, the debug overlay), so they idle, and after a while rest.
    func setFPS(_ fps: Int, everywhere: Bool = false, now: CFTimeInterval = CACurrentMediaTime()) {
        if lastBusy.count != overlays.count { lastBusy = overlays.map { _ in now } }
        for (i, o) in overlays.enumerated() {
            // A display a pet is about to reach onto is brought up to speed before it gets there, so its copy
            // doesn't wait on a slow redraw.
            let busy = everywhere || layers.contains { $0.isNear(o) || $0.isShown(on: o) }
            if busy { lastBusy[i] = now }
            o.isResting = now - lastBusy[i] > Self.restsAfter
            let rate = busy ? fps : o.isResting ? 1 : min(fps, 5)
            if o.skView.preferredFramesPerSecond != rate { o.skView.preferredFramesPerSecond = rate }
        }
    }

    func setPaused(_ paused: Bool) {
        overlays.forEach { $0.skView.isPaused = paused }
    }
}
#endif
