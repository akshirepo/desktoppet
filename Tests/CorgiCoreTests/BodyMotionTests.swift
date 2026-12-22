import XCTest
@testable import CorgiCore

final class BodyMotionTests: XCTestCase {
    private let floor = CGRect(x: 0, y: 0, width: 2000, height: 1000)
    private func setUpBody() -> (Body, World) {
        var config = BodyConfig()
        config.walkEase = 12
        config.turnEase = 7
        config.roamEase = 6
        let world = World(provider: NoWindows(), screens: [floor])
        let body = Body(position: CGPoint(x: 600, y: 0), config: config)
        world.refresh()
        for _ in 0..<60 { body.step(dt: 1.0 / 60, world: world) }
        XCTAssertEqual(body.mode, .grounded)
        return (body, world)
    }

    private final class NoWindows: WindowListProvider { func visibleWindows() -> [WindowInfo] { [] } }

    /// Runs `seconds` at 60 fps and returns the angles on the way.
    private func run(_ motion: inout BodyMotion, _ body: Body, _ world: World, _ seconds: Double, each: (Int) -> Void = { _ in }) -> [CGFloat] {
        (0..<Int(seconds * 60)).map { i in
            each(i)
            body.step(dt: 1.0 / 60, world: world)
            motion.step(dt: 1.0 / 60, body: body, grip: 76)
            return motion.angle
        }
    }

    func testStandingStillItsExactlyStraight() {
        let (body, world) = setUpBody()
        var motion = BodyMotion()
        XCTAssertEqual(Set(run(&motion, body, world, 1)), [0])
        XCTAssertEqual(motion.stretch, 1)
        XCTAssertEqual(motion.lift, 0)
    }

    func testLeansIntoARunRocksBackWhenItStopsAndSettles() {
        let (body, world) = setUpBody()
        var motion = BodyMotion()
        let start = run(&motion, body, world, 0.4) { _ in body.walk(direction: 1, speed: 240) }
        XCTAssertLessThan(start.min() ?? 0, -0.02)
        XCTAssertGreaterThan(start.min() ?? 0, -0.2)
        _ = run(&motion, body, world, 1) { _ in body.walk(direction: 1, speed: 240) }
        XCTAssertEqual(motion.angle, 0, accuracy: 0.004)
        body.stop()
        let stop = run(&motion, body, world, 0.4)
        XCTAssertGreaterThan(stop.max() ?? 0, 0.02)
        _ = run(&motion, body, world, 1.5)
        XCTAssertEqual(motion.angle, 0)
    }

    func testSwingsFromYourHandAndComesToRest() {
        let (body, world) = setUpBody()
        var motion = BodyMotion()
        body.pickUp()
        let swing = run(&motion, body, world, 0.5) { i in
            if i < 12 { body.moveHeld(to: CGPoint(x: 600 + CGFloat(i) * 20, y: 300)) }
        }
        // Pulled to the right, the feet stay behind on the left, then swing through.
        XCTAssertLessThan(swing.min() ?? 0, -0.15)
        XCTAssertGreaterThan(swing.max() ?? 0, 0.1)
        XCTAssertLessThanOrEqual(swing.map(abs).max() ?? 9, BodyMotion.widestSwing)
        XCTAssertEqual(motion.pivot, 76, accuracy: 1)
        _ = run(&motion, body, world, 6)
        XCTAssertEqual(motion.angle, 0, accuracy: 0.01)
    }

    func testStretchesInAFallAndSquashesOnLanding() {
        let (body, world) = setUpBody()
        var motion = BodyMotion()
        body.pickUp()
        body.moveHeld(to: CGPoint(x: 600, y: 700))
        _ = run(&motion, body, world, 1)
        body.release()
        var tallest: CGFloat = 0, shortest: CGFloat = 2
        for _ in 0..<120 {
            body.step(dt: 1.0 / 60, world: world)
            motion.step(dt: 1.0 / 60, body: body, grip: 76)
            if body.mode == .airborne { tallest = max(tallest, motion.stretch) } else { shortest = min(shortest, motion.stretch) }
        }
        XCTAssertGreaterThan(tallest, 1.03)
        XCTAssertLessThan(shortest, 0.995)
        XCTAssertEqual(motion.stretch, 1)
    }

    func testFlyingTipsItsNoseUpAndHangingItBobs() {
        let (body, world) = setUpBody()
        var motion = BodyMotion()
        body.startRoaming()
        _ = run(&motion, body, world, 0.8) { _ in body.roam(toward: CGPoint(x: 1500, y: 900), speed: 240) }
        XCTAssertGreaterThan(motion.angle, 0.05)
        body.hover()
        var lifts: [CGFloat] = []
        for _ in 0..<180 {
            _ = run(&motion, body, world, 1.0 / 60)
            lifts.append(motion.lift)
        }
        XCTAssertEqual(motion.angle, 0, accuracy: 0.01)
        XCTAssertGreaterThan((lifts.max() ?? 0) - (lifts.min() ?? 0), 3)
    }

    func testFliesOverWithoutSailingPastAndGlidesToAStop() {
        let (body, world) = setUpBody()
        body.startRoaming()
        let goal = CGPoint(x: 1100, y: 500)
        var farthest: CGFloat = 0
        for _ in 0..<360 {
            body.roam(toward: goal, speed: 240)
            body.step(dt: 1.0 / 60, world: world)
            farthest = max(farthest, body.position.x)
        }
        XCTAssertEqual(body.position.x, goal.x, accuracy: 3)
        XCTAssertLessThan(farthest, goal.x + 6)
    }

    /// Turning round it slows down and sets off again, over about the time the turn takes to draw.
    func testTurnsRoundWithoutSnapping() {
        let (body, world) = setUpBody()
        for _ in 0..<60 { body.walk(direction: 1, speed: 70); body.step(dt: 1.0 / 60, world: world) }
        XCTAssertEqual(body.groundSpeed, 70)
        body.walk(direction: -1, speed: 70)
        body.step(dt: 1.0 / 60, world: world)
        XCTAssertGreaterThan(body.groundSpeed, 40)
        for _ in 0..<40 { body.step(dt: 1.0 / 60, world: world) }
        XCTAssertEqual(body.groundSpeed, -70, accuracy: 1)
    }
}
