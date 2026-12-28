#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit
import XCTest
@testable import DesktopPet

/// Films the two of them doing things together: `FILM=/tmp/film SCENES=both-nuzzle swift test --filter FilmTests`, with
/// any of `Duo.Scene` after the dash. The directing, the walking and the pictures are the app's own.
final class CoupleFilmTests: XCTestCase {
    func testFilm() throws {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["FILM"] else { throw XCTSkip("set FILM to a folder") }
        let only = env["SCENES"]?.split(separator: ",").map(String.init)
        for scene in Duo.Scene.allCases where only?.contains("both-\(scene)") != false {
            let couple = try Couple(folder: URL(fileURLWithPath: out).appendingPathComponent("both-\(scene)"),
                                    seed: env["SEED"].flatMap(UInt64.init) ?? 3)
            couple.play(scene)
            couple.camera.finish()
        }
    }
}

private final class Couple {
    final class Actor {
        let backend: FrameSequenceBackend
        let body: Body
        let playback: AnimationPlayback
        let executor = BehaviorExecutor()
        var behavior = Behavior.idle
        var left = 0.0
        var pose: AnimState?
        var next: AnimState?
        var sharesTV = false

        init(pack: URL, at x: CGFloat) throws {
            backend = try FrameSequenceBackend(packURL: pack)
            playback = AnimationPlayback(backend: backend, graph: TransitionGraph(postures: backend.postures, bridges: backend.bridgeNames,
                                                                                  direct: backend.directPairs))
            var config = BodyConfig()
            config.walkEase = 12
            config.turnEase = 7
            body = Body(position: CGPoint(x: x, y: 0), config: config)
        }

        func take(_ b: Behavior, for seconds: Double, in world: World) {
            behavior = b
            left = seconds
            pose = nil
            getSet(nil)
            executor.begin(b, body: body, world: world, cursor: .zero)
        }

        func getSet(_ next: AnimState?) {
            self.next = next
            backend.holdStill(next != nil)
            if let next { backend.prepare([.state(next)]) }
        }
    }

    let camera: Camera
    private let actors: [Actor]
    private let duo: Duo
    private let world: World
    private var ball: SKNode?
    private final class NoWindows: WindowListProvider { func visibleWindows() -> [WindowInfo] { [] } }
    private static let dt = 1.0 / 60

    init(folder: URL, seed: UInt64) throws {
        let packs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/Packs")
        actors = [try Actor(pack: packs.appendingPathComponent("SheepPack"), at: 200),
                  try Actor(pack: packs.appendingPathComponent("CorgiPack"), at: 600)]
        world = World(provider: NoWindows(), screens: [CGRect(x: 0, y: 0, width: 760, height: 360)], bodyBounds: actors[0].backend.movementBounds)
        world.refresh()
        duo = Duo(rng: SeededRandom(seed: seed))
        camera = try Camera(nodes: actors.map(\.backend.node), folder: folder)
        for actor in actors { while actor.body.mode != .grounded { actor.body.step(dt: Self.dt, world: world) } }
    }

    /// Until they've been back to what they were doing for a moment, or for half a minute of something quiet.
    func play(_ scene: Duo.Scene) {
        run(0.5)
        duo.ask(for: scene)
        run(1)
        var after = 0.0, all = 0.0
        while after < 1.5, all < 45 {
            run(0.25)
            all += 0.25
            if !duo.isPlaying { after += actors.contains { [.idle, .sit].contains($0.behavior) } ? 0.25 : 0.08 }
        }
    }

    private func one(_ a: Actor) -> Duo.One {
        var one = Duo.One(behavior: a.behavior, x: a.body.position.x, floor: a.body.standingOn)
        one.facingRight = a.body.facingRight
        one.isAtEase = a.behavior != .together
        one.isFree = false                      // no ideas of their own
        one.isMoving = a.body.isMoving
        one.isThere = a.behavior == .together && a.executor.isAtMeeting
        let isShown = a.playback.transitionTarget == nil && a.pose != nil && a.playback.currentState == a.pose
        one.isReady = isShown && a.backend.isWaiting && a.next.map { a.backend.prepare([.state($0)]) } ?? false
        one.isDone = isShown && a.backend.isPlayedOut
        if let nose = a.backend.meeting(in: .nuzzle) { (one.nose, one.touch) = (nose.at.x, nose.after) }
        if let ball = a.backend.meeting(in: .pass) { (one.foot, one.contact) = (ball.at.x, ball.after) }
        return one
    }

    private func follow(_ cue: Duo.Cue) {
        switch cue {
        case .go(let i, let x, let right, let running, let pose):
            if actors[i].behavior != .together { actors[i].take(.together, for: 60, in: world) }
            actors[i].pose = pose
            actors[i].executor.meet(at: x, facingRight: right, running: running)
        case .pose(let i, let pose): actors[i].pose = pose
        case .getSet(let i, let next): actors[i].getSet(next)
        case .begin(let i, let b, let seconds): actors[i].take(b, for: seconds, in: world)
        case .watchAlong(let i, let seconds):
            actors[i].take(.watchTV, for: seconds, in: world)
            actors[i].sharesTV = true
        case .cheer(let i): actors[i].backend.want("hop")
        case .hearts: for a in actors { Effects.floatDoodle("heart", fallback: "❤️", on: a.backend.node, height: 85, from: CGPoint(x: a.body.facingRight ? 25 : -25, y: 85)) }
        case .ballOut(let i):
            let node = Effects.makeBall(actors[i].backend.ball)
            node.zPosition = 15
            camera.scene.addChild(node)
            ball = node
        case .ballAway:
            ball.map(Effects.pop)
            ball = nil
        case .part(let i): actors[i].take(.idle, for: 5, in: world)
        case .tagged(let i): Effects.floatDoodle("exclamation", fallback: "❗", on: actors[i].backend.node, height: 90)
        default: break
        }
    }

    private func run(_ seconds: Double) {
        let floor = actors[0].body.position.y
        for i in 0..<Int(seconds / Self.dt) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            duo.update(dt: Self.dt, actors.map(one)).forEach(follow)
            for a in actors {
                a.playback.advance(dt: Self.dt, mode: a.body.mode)
                a.left -= Self.dt
                if a.playback.holdsGroundedMotion(in: a.body.mode) { a.body.stop() } else {
                    _ = a.executor.step(a.behavior, body: a.body, world: world, cursor: .zero)
                }
                a.body.step(dt: Self.dt, world: world)
                var state = animState(for: a.behavior, mode: a.body.mode, isMoving: a.body.isMoving, isRunning: a.body.isRunning)
                if a.behavior == .together, a.executor.isAtMeeting, let pose = a.pose { state = pose }
                if state == .watch, a.sharesTV { state = .watchAlong }
                a.playback.update(state, mode: a.body.mode, for: a.behavior)
                a.backend.setFacing(right: a.body.facingRight, animated: true, dt: Self.dt)
                a.backend.setShadow(drop: 0)
                if a.playback.transitionTarget == nil {
                    switch a.playback.currentState {
                    case .walk: a.backend.pace = min(1.5, max(0.5, abs(a.body.groundSpeed) / 70))
                    case .run: a.backend.pace = min(1.3, max(0.6, abs(a.body.groundSpeed) / 240))
                    default: break
                    }
                }
                a.backend.advance(dt: Self.dt, body: a.body)
                a.backend.node.position = CGPoint(x: a.body.position.x, y: a.body.position.y - floor + 24)
            }
            if let ball, let spot = duo.ball {
                ball.position = CGPoint(x: spot.x, y: 24 + ball.frame.height / 2 * 0.95 + spot.height)
                ball.zRotation = spot.angle
            }
            if i % 2 == 0 { camera.shoot() }
        }
    }
}
#endif
