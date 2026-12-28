#if canImport(AppKit)
import AppKit
import CorgiCore
import Metal
import SpriteKit
import XCTest
@testable import DesktopPet

/// Films the pet the way the app plays it, with no window: `FILM=/tmp/film swift test --filter FilmTests` writes a
/// folder of PNGs per scene (30 fps, 2x). For looking at how it moves; without the variable it's skipped.
final class FilmTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    func testFilm() throws {
        guard let out = ProcessInfo.processInfo.environment["FILM"] else { throw XCTSkip("set FILM to a folder") }
        let only = ProcessInfo.processInfo.environment["SCENES"]?.split(separator: ",").map(String.init)
        let pack = ProcessInfo.processInfo.environment["PACK"] ?? "SheepPack"
        for (name, scene) in scenes where only?.contains(name) != false {
            let set = try Stage(pack: root.appendingPathComponent("Assets/Packs/" + pack),
                              shows: ProcessInfo.processInfo.environment["SHOWS"].map { URL(fileURLWithPath: $0) },
                              folder: URL(fileURLWithPath: out).appendingPathComponent(name))
            scene(set)
            set.camera.finish()
        }
    }

    private var scenes: [(String, (Stage) -> Void)] {
        [
            ("idle", { $0.pose(.idle, 30) }),
            ("sit", { $0.pose(.idle, 1); $0.pose(.sit, 30); $0.pose(.idle, 2) }),
            ("sleep", { $0.pose(.sit, 1); $0.pose(.sleep, 26); $0.pose(.sit, 5) }),
            ("readSleep", { $0.pose(.sit, 1); $0.pose(.readSleep, 14); $0.pose(.sit, 3) }),
            ("music", { $0.pose(.sit, 1); $0.pose(.music, 30); $0.pose(.sit, 2) }),
            ("read", { $0.pose(.sit, 1); $0.pose(.read, 30); $0.pose(.sit, 2) }),
            ("watch", { $0.pose(.sit, 1); $0.pose(.watch, 40); $0.pose(.sit, 2) }),
            ("ask", { $0.pose(.sit, 1); $0.pose(.beg, 14); $0.pose(.sit, 2); $0.pose(.wave, 3); $0.pose(.idle, 2) }),
            ("eat", { $0.pose(.idle, 1); $0.pose(.eat, 3.7); $0.pose(.eatHalf, 2.7); $0.pose(.eatEmpty, 3.6); $0.pose(.idle, 1) }),
            ("drink", { $0.pose(.sit, 1); $0.pose(.drink, 2.8); $0.pose(.drinkHalf, 1.8); $0.pose(.drinkEmpty, 2.4)
                        $0.pose(.refreshed, 2); $0.pose(.sit, 1) }),
            ("thirsty", { $0.pose(.idle, 1); $0.pose(.thirsty, 24); $0.pose(.idle, 1) }),
            ("happy", { $0.pose(.sit, 1); $0.pose(.happy, 12); $0.pose(.sit, 1) }),
            ("pet", { set in
                for (state, feeling) in [(AnimState.idle, AnimState.happy), (.idle, .wiggle), (.sit, .happy), (.sit, .wiggle), (.sleep, .happy)] {
                    set.pose(state, 2)
                    set.react(feeling)
                    set.pose(state == .sleep ? .idle : state, state == .sleep ? 6 : 3)
                }
            }),
            ("kick", { $0.pose(.idle, 1); $0.pose(.kick, 30); $0.pose(.idle, 1) }),
            ("walk", { set in
                set.pose(.idle, 1)
                set.walk(1, speed: 70, 2.5)
                set.walk(-1, speed: 70, 3)
                set.pose(.idle, 2)
                set.walk(1, speed: 42, 2)
                set.pose(.idle, 1)
            }),
            ("run", { set in
                set.pose(.idle, 0.6)
                set.walk(1, speed: 240, 1.4)
                set.walk(-1, speed: 240, 1.4)
                set.pose(.idle, 2)
            }),
            ("gait", { set in
                set.pose(.idle, 0.6)
                set.walk(1, speed: 70, 1.2)
                set.walk(1, speed: 240, 0.9)
                set.walk(-1, speed: 70, 1.6)
                set.walk(-1, speed: 240, 1)
                set.pose(.idle, 1)
            }),
            ("tricks", { set in
                for trick in Trick.allCases {
                    let start: AnimState = trick == .paw ? .sit : .idle
                    set.pose(start, 0.7)
                    set.pose(trick.state, 2.9)
                    set.pose(start, 0.6)
                }
            }),
            ("ready", { $0.pose(.idle, 0.5); $0.pose(.ready, 24); $0.pose(.idle, 1) }),
            ("along", { $0.pose(.sit, 0.7); $0.pose(.watchAlong, 14); $0.pose(.sit, 1) }),
            ("turnBack", { $0.pose(.idle, 1); $0.pose(.back, 14); $0.pose(.idle, 1.5) }),
            ("catch", { set in
                set.body.startRoaming()
                set.throwBall(at: CGPoint(x: 440, y: 205))
                set.fly(to: CGPoint(x: 420, y: 170), 0.8)
                set.catchBall()
                set.fly(to: CGPoint(x: 420, y: 170), 1.2, as: .holdBall)
                set.body.stopRoaming(gently: true)
                set.comeDown(as: .holdBall)
                set.pose(.kick, 4)
            }),
            ("askTurn", { $0.pose(.sit, 0.5); $0.pose(.beg, 4); $0.body.face(right: false); $0.pose(.beg, 4) }),
            ("scared", { $0.pose(.idle, 0.5); $0.pose(.scared, 16); $0.pose(.idle, 1) }),
            ("bath", { $0.pose(.idle, 1); $0.pose(.bath, 17); $0.pose(.idle, 2) }),
            ("window", { set in
                for spot in [AnimState.clingPeek, .clingSit, .clingHang, .clingLeft, .clingRight] { set.cling(spot, 16) }
            }),
            ("edge", { set in
                for spot in [AnimState.peekEdge, .holdEdge] { set.hide(spot, 20) }
            }),
            ("listen", { set in
                for state in [AnimState.idle, .sit, .read, .music, .watch] {
                    if state != .idle { set.pose(.sit, 0.5) }
                    set.pose(state, 3)
                    set.backend.listen(true)
                    set.pose(state, 6)
                    set.backend.listen(false)
                    set.pose(state, 3)
                }
            }),
            ("tv", { set in
                set.pose(.sit, 0.5)
                set.pose(.watch, 5)
                set.backend.zap()
                set.pose(.watch, 4.5)
                set.pose(.sit, 1)
                set.body.face(right: false)
                set.pose(.sit, 0.7)
                set.pose(.watch, 4.5)
                set.backend.zap()
                set.pose(.watch, 1.5)
                set.pose(.sit, 1)
            }),
            ("throw", { set in
                for (from, hand) in [(CGPoint(x: 240, y: 120), CGVector(dx: 900, dy: 350)), (CGPoint(x: 560, y: 60), CGVector(dx: -500, dy: 500))] {
                    set.pose(.idle, 0.4)
                    set.body.pickUp()
                    set.hold(0.5) { t in CGPoint(x: from.x + hand.dx * 0.12 * (t - 0.5), y: from.y + hand.dy * 0.12 * (t - 0.5)) }
                    set.body.release(hand: hand)
                    set.pose(.idle, 2.6)
                }
            }),
            ("newyear", { set in
                set.pose(.idle, 0.3)
                Effects.fireworks(on: set.backend.node, height: set.backend.size.height, leaning: 1)
                set.pose(.wave, 7)
            }),
            ("fly", { set in
                set.body.startRoaming()
                set.fly(to: CGPoint(x: 560, y: 170), 3)
                set.fly(to: CGPoint(x: 180, y: 90), 3)
                set.fly(to: CGPoint(x: 180, y: 90), 2)
            }),
            ("hand", { set in
                set.pose(.idle, 1)
                set.body.pickUp()
                set.hold(2.4) { t in CGPoint(x: 400 + 160 * sin(t * 5), y: 150 + 40 * sin(t * 2.2)) }
                set.hold(1.4) { _ in CGPoint(x: 330, y: 190) }
                set.body.release()
                set.pose(.idle, 3)
            }),
        ]
    }
}

/// The stage: a floor, the pet's body on it, its poses, and a camera on all of it.
private final class Stage {
    let backend: FrameSequenceBackend
    let body: Body
    let camera: Camera
    private let world: World
    private let playback: AnimationPlayback
    /// Where its feet stand: a little above the bottom of the screen, by the room under them in the pictures.
    private let floor: CGFloat
    private final class NoWindows: WindowListProvider { func visibleWindows() -> [WindowInfo] { [] } }
    private static let dt = 1.0 / 60

    init(pack: URL, shows: URL? = nil, folder: URL) throws {
        backend = try FrameSequenceBackend(packURL: pack, shows: shows)
        playback = AnimationPlayback(backend: backend, graph: TransitionGraph(postures: backend.postures, bridges: backend.bridgeNames,
                                                                              direct: backend.directPairs))
        world = World(provider: NoWindows(), screens: [CGRect(x: 0, y: 0, width: 760, height: 360)], bodyBounds: backend.movementBounds)
        world.refresh()
        var config = BodyConfig()
        config.walkEase = 12
        config.turnEase = 7
        config.roamEase = 6
        body = Body(position: CGPoint(x: 300, y: 0), config: config)
        camera = try Camera(nodes: [backend.node], folder: folder)
        while body.mode != .grounded { body.step(dt: Self.dt, world: world) }
        floor = body.position.y
    }

    func pose(_ state: AnimState, _ seconds: Double) {
        run(seconds) { [body] _ in
            body.stop()
            return body.mode == .airborne ? .fall : body.mode == .roaming ? .roam : state
        }
    }

    /// Petted.
    func react(_ feeling: AnimState) { playback.requestReaction(feeling, mode: body.mode) }

    func walk(_ direction: CGFloat, speed: CGFloat, _ seconds: Double) {
        run(seconds) { [body, playback] _ in
            if playback.holdsGroundedMotion(in: body.mode) { body.stop() } else { body.walk(direction: direction, speed: speed) }
            return speed > 112 ? .run : .walk
        }
    }

    func fly(to p: CGPoint, _ seconds: Double, as flying: AnimState = .roam) {
        run(seconds, for: .chaseCursor) { [body, playback] _ in
            let there = hypot(p.x - body.position.x, p.y - body.position.y) < 2 + body.glide
            if there || playback.holdsGroundedMotion(in: body.mode) { body.hover() } else { body.roam(toward: p, speed: 240) }
            return flying == .roam && body.velocity == .zero ? .idle : flying
        }
    }

    private lazy var ball = Effects.makeBall(backend.ball)
    func throwBall(at p: CGPoint) {
        ball.position = p
        backend.node.scene?.addChild(ball)
    }
    func catchBall() {
        ball.zPosition = 20
        ball.move(toParent: backend.node)
        run(Self.dt) { [body] _ in body.hover(); return .holdBall }
    }

    /// Floats down until it's on the floor.
    func comeDown(as state: AnimState) {
        for _ in 0..<40 where body.mode != .grounded { run(0.1) { _ in state } }
    }

    /// Holding on to a stand-in window, its edge where the app puts it.
    func cling(_ state: AnimState, _ seconds: Double) {
        let at = CGPoint(x: 380, y: 150)
        let far = CGSize(width: 300, height: 130)
        let window: CGRect
        switch state {
        case .clingSit, .clingPeek: window = CGRect(x: at.x - 150, y: at.y - far.height, width: far.width, height: far.height)
        case .clingHang: window = CGRect(x: at.x - 150, y: at.y, width: far.width, height: far.height)
        case .clingLeft: window = CGRect(x: at.x, y: at.y - 65, width: far.width, height: far.height)
        default: window = CGRect(x: at.x - far.width, y: at.y - 65, width: far.width, height: far.height)
        }
        still(state, seconds, mode: .clinging, at: at, behind: window)
    }

    /// Behind the left edge of the screen: everything left of the line is another world.
    func hide(_ state: AnimState, _ seconds: Double) {
        let at = CGPoint(x: 240, y: state == .peekEdge ? 24 : 130)
        let edge = at.x + backend.bounds(for: state).minX
        still(.idle, 0.5, mode: .grounded, at: at, behind: CGRect(x: 0, y: 0, width: edge, height: 320))
        still(state, seconds, mode: .peeking, at: at, behind: CGRect(x: 0, y: 0, width: edge, height: 320))
        still(.idle, 2.5, mode: .grounded, at: at, behind: CGRect(x: 0, y: 0, width: edge, height: 320))
    }

    private func still(_ state: AnimState, _ seconds: Double, mode: BodyMode, at place: CGPoint, behind window: CGRect) {
        camera.window(window)
        for i in 0..<Int(seconds / Self.dt) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            playback.advance(dt: Self.dt, mode: mode)
            playback.update(state, mode: mode)
            backend.setFacing(right: true, animated: false, dt: Self.dt)
            backend.setShadow(drop: nil)
            backend.advance(dt: Self.dt, body: body)
            backend.node.position = place
            if i % 2 == 0 { camera.shoot() }
        }
    }

    func hold(_ seconds: Double, at place: @escaping (Double) -> CGPoint) {
        run(seconds) { [body] t in
            body.moveHeld(to: place(t))
            return .scared
        }
    }

    private func run(_ seconds: Double, for purpose: Behavior? = nil, _ step: (Double) -> AnimState) {
        for i in 0..<Int(seconds / Self.dt) {
            // Loading happens in the background, as in the app.
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            playback.advance(dt: Self.dt, mode: body.mode)
            let state = step(Double(i) * Self.dt)
            let floating = body.isFloatingDown
            if body.step(dt: Self.dt, world: world) == .landed, !floating { playback.requestReaction(.land, mode: body.mode) }
            playback.update(state, mode: body.mode, for: purpose)
            backend.setFacing(right: body.facingRight, animated: body.mode == .grounded || body.mode == .roaming, dt: Self.dt)
            backend.setShadow(drop: max(0, body.position.y - floor))
            if playback.transitionTarget == nil {
                switch playback.currentState {
                case .walk: backend.pace = min(1.5, max(0.5, abs(body.groundSpeed) / 70))
                case .run: backend.pace = min(1.3, max(0.6, abs(body.groundSpeed) / 240))
                default: break
                }
            }
            backend.advance(dt: Self.dt, body: body)
            backend.node.position = CGPoint(x: body.position.x, y: body.position.y - floor + 24)
            if ball.parent === backend.node { _ = Effects.hand(ball, to: backend, facingRight: body.facingRight, dt: Self.dt) }
            if i % 2 == 0 { camera.shoot() }
        }
    }
}

final class Camera {
    private let folder: URL
    private let renderer: SKRenderer
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let size = CGSize(width: 760, height: 320)
    private var count = 0
    private var time: TimeInterval = 1

    let scene: SKScene

    init(nodes: [SKNode], folder: URL) throws {
        self.folder = folder
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        queue = try XCTUnwrap(device.makeCommandQueue())
        renderer = SKRenderer(device: device)
        scene = SKScene(size: size)
        let floor = SKSpriteNode(color: NSColor(white: 0.62, alpha: 1), size: CGSize(width: size.width, height: 24))
        floor.position = CGPoint(x: size.width / 2, y: 12)
        floor.zPosition = -10
        scene.addChild(floor)
        nodes.forEach(scene.addChild)
        pane.zPosition = -9
        scene.addChild(pane)
        renderer.scene = scene
    }

    /// Something to hold on to or hide behind.
    private let pane = SKSpriteNode(color: NSColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1), size: .zero)
    func window(_ r: CGRect) {
        pane.size = r.size
        pane.position = CGPoint(x: r.midX, y: r.midY)
    }

    func shoot() {
        time += 1.0 / 30
        renderer.update(atTime: time)
        let w = Int(size.width) * 2, h = Int(size.height) * 2
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.8, 0.84, 0.89, 1)
        pass.colorAttachments[0].storeAction = .store
        renderer.render(withViewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: buffer, renderPassDescriptor: pass)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        target.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        count += 1
        let url = folder.appendingPathComponent(String(format: "%04d.png", count))
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let out = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(out, image, nil)
        CGImageDestinationFinalize(out)
    }

    func finish() { XCTAssertGreaterThan(count, 0) }
}
#endif
