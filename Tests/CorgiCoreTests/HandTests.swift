import XCTest
@testable import CorgiCore

/// Your hand: throwing the pet and its ball, playing fetch, tickling.
final class HandTests: XCTestCase {
    private final class NoWindows: WindowListProvider { func visibleWindows() -> [WindowInfo] { [] } }
    private let dt = 1.0 / 60

    private func world(_ screens: [CGRect] = [CGRect(x: 0, y: 0, width: 1440, height: 900)]) -> World {
        let w = World(provider: NoWindows(), screens: screens, bodyBounds: CGRect(x: -60, y: 0, width: 120, height: 95))
        w.refresh()
        return w
    }

    // MARK: How fast

    func testAThrowIsHowFastYourHandWasGoing() {
        var hand = HandSpeed()
        for i in 0...20 { hand.moved(to: CGPoint(x: 100 + 10 * Double(i), y: 50 - 5 * Double(i)), at: Double(i) / 60) }
        let v = hand.velocity(at: 20.0 / 60)
        XCTAssertEqual(v.dx, 600, accuracy: 1)
        XCTAssertEqual(v.dy, -300, accuracy: 1)
        XCTAssertEqual(hand.velocity(at: 20.0 / 60 + 0.2), .zero, "it stopped before it let go")
        XCTAssertEqual(HandSpeed().velocity(at: 1), .zero)
    }

    // MARK: Throwing the pet

    private func held(at p: CGPoint) -> Body {
        let body = Body(position: p)
        body.pickUp()
        return body
    }

    func testPutDownGentlyItDropsAsBefore() {
        let body = held(at: CGPoint(x: 700, y: 400)), w = world()
        body.release(hand: CGVector(dx: 200, dy: 100))
        XCTAssertFalse(body.isFlung)
        while body.mode == .airborne { XCTAssertNotEqual(body.step(dt: dt, world: w), .bounced) }
        XCTAssertEqual(body.position, CGPoint(x: 700, y: 0))
    }

    func testThrownItFliesTheWayYouThrewItBouncesAndLands() {
        let body = held(at: CGPoint(x: 400, y: 300)), w = world()
        body.release(hand: CGVector(dx: -900, dy: 700))
        XCTAssertTrue(body.isFlung)
        XCTAssertFalse(body.facingRight)
        var bounces = 0, seconds = 0.0, highest = 0.0
        while body.mode == .airborne, seconds < 10 {
            if body.step(dt: dt, world: w) == .bounced { bounces += 1 }
            seconds += dt
            highest = max(highest, body.position.y)
        }
        XCTAssertEqual(body.mode, .grounded)
        XCTAssertFalse(body.isFlung)
        XCTAssertGreaterThan(highest, 350)
        XCTAssertTrue((1...4).contains(bounces), "\(bounces)")
        XCTAssertLessThan(seconds, 4)
    }

    func testWhereverAndHoweverHardYouThrowItItComesDownOnAFloor() {
        let setups = [[CGRect(x: 0, y: 0, width: 1440, height: 900)],
                      [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1440, y: 200, width: 1920, height: 1080)],
                      [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -300, y: 900, width: 1920, height: 1080)]]
        var rng = SeededRandom(seed: 11)
        for screens in setups {
            let w = world(screens), areas = w.movementScreens
            for i in 0..<300 {
                let area = areas[i % screens.count]
                let body = held(at: CGPoint(x: .random(in: area.minX...area.maxX, using: &rng), y: .random(in: area.minY...area.maxY, using: &rng)))
                let hand = CGVector(dx: .random(in: -6000...6000, using: &rng), dy: .random(in: -6000...6000, using: &rng))
                body.release(hand: hand)
                XCTAssertLessThanOrEqual(hypot(body.velocity.dx, body.velocity.dy), body.config.fastestFling + 1)
                var seconds = 0.0
                while body.mode == .airborne, seconds < 12 {
                    body.step(dt: dt, world: w)
                    body.keepOnScreen(w)
                    seconds += dt
                    XCTAssertTrue(screens.contains { $0.insetBy(dx: -2, dy: -2).contains(body.position) }, "\(body.position) after \(hand)")
                }
                XCTAssertEqual(body.mode, .grounded, "\(hand)")
            }
        }
    }

    // MARK: The ball

    private func ball(at p: CGPoint = CGPoint(x: 700, y: 300)) -> Ball {
        Ball(start: p, screens: [CGRect(x: 0, y: 0, width: 1440, height: 900)], rng: SeededRandom(seed: 3))
    }

    func testInYourHandItGoesWhereYouGoAndIsntCaughtOrPopped() {
        let b = ball()
        b.hold(at: CGPoint(x: 300, y: 500))
        for _ in 0..<3000 { b.step(dt: dt) }
        XCTAssertEqual(b.position, CGPoint(x: 300, y: 500))
        XCTAssertEqual(b.state, .inYourHand)
        XCTAssertFalse(b.popped)
        b.hold(at: CGPoint(x: -500, y: 5000))
        XCTAssertTrue(rects(b.area, contain: b.position))
    }

    func testThrownItBouncesInsideTheScreenAndComesToRest() {
        var rng = SeededRandom(seed: 2)
        for _ in 0..<200 {
            let b = ball()
            b.hold(at: CGPoint(x: 700, y: 400))
            b.letGo(hand: CGVector(dx: .random(in: -5000...5000, using: &rng), dy: .random(in: -5000...5000, using: &rng)))
            XCTAssertEqual(b.state, .rising)
            XCTAssertTrue(b.thrownByHand)
            for _ in 0..<Int(14 / dt) {
                b.step(dt: dt)
                XCTAssertTrue(rects(b.area, contain: b.position), "\(b.position)")
            }
            XCTAssertEqual(b.state, .loose)
            let there = b.position
            b.step(dt: dt)
            XCTAssertEqual(b.position.x, there.x, accuracy: 0.5)
            XCTAssertEqual(b.position.y, b.area[0].minY, accuracy: 1)
        }
    }

    func testTheOneItBringsBackWaitsForYouAndIsThenAnyones() {
        let b = Ball(offeredFrom: CGPoint(x: 500, y: 300), to: CGPoint(x: 560, y: 330), area: ball().area)
        for _ in 0..<Int(3 / dt) { b.step(dt: dt) }
        XCTAssertEqual(b.state, .offered)
        XCTAssertLessThan(hypot(b.position.x - 560, b.position.y - 330), 8)
        for _ in 0..<Int(7 / dt) { b.step(dt: dt) }
        XCTAssertEqual(b.state, .loose)
        XCTAssertFalse(b.thrownByHand)
    }

    /// The whole game, as the app runs it.
    func testFetch() {
        let w = world(), cursor = CGPoint(x: 300, y: 450)
        let ex = BehaviorExecutor(rng: SeededRandom(seed: 1)), body = Body(position: CGPoint(x: 700, y: 200))
        var b: Ball? = ball()
        var log: [String] = []
        ex.onBallCaught = { b = nil; ex.ballPosition = nil; log.append("caught") }
        ex.onBallOffered = {
            log.append("back at \(Int(hypot(body.position.x - cursor.x, body.position.y - cursor.y)) < 160 ? "you" : "nobody")")
            b = Ball(offeredFrom: body.position, to: CGPoint(x: body.position.x - 60, y: body.position.y + 50), area: self.ball().area)
        }
        func run(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
            for _ in 0..<Int(seconds / dt) {
                if let b {
                    b.step(dt: dt)
                    ex.ballPosition = b.position
                    ex.bringsBallBack = b.thrownByHand
                    ex.ballState = b.state
                }
                if ex.step(.ballChase, body: body, world: w, cursor: cursor) { return true }
                if let e = body.step(dt: dt, world: w), ex.handle(e, behavior: .ballChase, body: body) { log.append("plays"); return true }
                if done() { return false }
            }
            return false
        }
        ex.begin(.ballChase, body: body, world: w, cursor: cursor)
        b?.hold(at: cursor)
        _ = run(6)
        XCTAssertEqual(log, [], "it doesn't take it out of your hand")
        XCTAssertLessThan(hypot(body.position.x - cursor.x, body.position.y - cursor.y), ex.followDistance + 1)
        for _ in 0..<3 {
            b?.hold(at: cursor)
            b?.letGo(hand: CGVector(dx: 1200, dy: 500))
            log = []
            _ = run(20) { log.count == 2 }
            XCTAssertEqual(log, ["caught", "back at you"])
            XCTAssertFalse(ex.carryingBall)
        }
        // Left hanging there, it's the pet's again.
        log = []
        XCTAssertTrue(run(30))
        XCTAssertEqual(log, ["caught", "plays"])
        XCTAssertTrue(ex.carryingBall)
    }

    // MARK: Tickling

    private func rub(_ t: inout Tickle, strokes: Int, width: Double, seconds: Double, from start: Double = 0) -> Int {
        var times = 0
        let steps = Int(seconds * 60)
        for i in 0..<steps {
            let phase = Double(i) / Double(steps) * Double(strokes)
            let x = width * abs(phase.truncatingRemainder(dividingBy: 2) - 1)
            if t.feel(x, touching: true, at: start + Double(i) / 60) { times += 1 }
        }
        return times
    }

    func testRubbingItQuicklyTickles() {
        var t = Tickle()
        XCTAssertEqual(rub(&t, strokes: 8, width: 40, seconds: 1.2), 1)
        XCTAssertEqual(rub(&t, strokes: 8, width: 40, seconds: 1.2, from: 1.3), 0, "it needs a breather")
        XCTAssertEqual(rub(&t, strokes: 8, width: 40, seconds: 1.2, from: 8), 1)
    }

    func testJustPassingByOrRestingThereDoesnt() {
        var t = Tickle()
        XCTAssertEqual(rub(&t, strokes: 8, width: 40, seconds: 6), 0, "slow")
        XCTAssertEqual(rub(&t, strokes: 12, width: 5, seconds: 1.2, from: 10), 0, "a trembling hand")
        for i in 0..<60 { XCTAssertFalse(t.feel(Double(i) * 8, touching: true, at: 20 + Double(i) / 60)) }
        for i in 0..<60 { XCTAssertFalse(t.feel(i % 2 == 0 ? 0 : 50, touching: i % 6 != 0, at: 30 + Double(i) / 60)) }
    }
}
