import XCTest
@testable import CorgiCore

/// Wherever it's let go, whatever the displays look like, it has to end up standing on a floor soon.
final class LandingTests: XCTestCase {
    /// The packs' real canvas: 420x320 at 0.2971, feet 7.5% up.
    private let bounds = CGRect(x: -62.4, y: -7.1, width: 124.8, height: 95.1)

    private func world(_ visible: [CGRect], full: [CGRect]) -> World {
        let w = World(provider: FakeWindows(), screens: visible, bodyBounds: bounds)
        w.setScreens(visible, fullFrames: full)
        return w
    }

    /// Lets it go at `p` and runs the app's own order of things. Returns the seconds until it stands, and how often
    /// it was told it had started falling.
    private func drop(at p: CGPoint, in w: World, limit: TimeInterval = 10) -> (seconds: TimeInterval?, falls: Int) {
        let body = Body(position: p)
        body.pickUp()
        body.moveHeld(to: p)
        body.keepOnScreen(w)
        body.release()
        var falls = 0, t: TimeInterval = 0
        while t < limit {
            if body.keepOnScreen(w) == .startedFalling { falls += 1 }
            if body.step(dt: 1.0 / 60, world: w) == .startedFalling { falls += 1 }
            if body.keepOnScreen(w) == .startedFalling { falls += 1 }
            t += 1.0 / 60
            if body.mode == .grounded, w.segment(under: body.position) != nil { return (t, falls) }
        }
        return (nil, falls)
    }

    /// From the log of 2026-12-09: a laptop with its Dock showing and a monitor to the right whose floor is lower.
    /// Let go just left of where they meet, below the laptop's floor, it hung there falling for minutes.
    func testLandsWhenLetGoBelowTheFloorAtASeam() {
        let w = world([CGRect(x: 0, y: 90, width: 1728, height: 994), CGRect(x: 1728, y: 37, width: 1920, height: 1080)],
                      full: [CGRect(x: 0, y: 0, width: 1728, height: 1117), CGRect(x: 1728, y: 37, width: 1920, height: 1080)])
        for x in stride(from: CGFloat(1670), through: 1790, by: 3) {
            for y in stride(from: CGFloat(37), through: 130, by: 6) {
                let r = drop(at: CGPoint(x: x, y: y), in: w)
                XCTAssertNotNil(r.seconds, "never landed from \(x),\(y)")
                XCTAssertLessThanOrEqual(r.falls, 1, "kept starting to fall from \(x),\(y)")
            }
        }
    }

    func testLandsFromAnywhereOnAnyDisplayLayout() {
        var rng = SeededRandom(seed: 7)
        func pick(_ r: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: r, using: &rng).rounded() }
        let sizes = [CGSize(width: 1728, height: 1117), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440),
                     CGSize(width: 1080, height: 1920)]
        for layout in 0..<300 {
            var full = [CGRect(origin: .zero, size: sizes[0])]
            for _ in 0..<Int.random(in: 0...2, using: &rng) {
                let s = sizes.randomElement(using: &rng)!, base = full.randomElement(using: &rng)!
                let origin: CGPoint
                switch Int.random(in: 0..<4, using: &rng) {
                case 0: origin = CGPoint(x: base.maxX, y: base.minY + pick(-s.height + 60...base.height - 60))
                case 1: origin = CGPoint(x: base.minX - s.width, y: base.minY + pick(-s.height + 60...base.height - 60))
                case 2: origin = CGPoint(x: base.minX + pick(-s.width + 60...base.width - 60), y: base.maxY)
                default: origin = CGPoint(x: base.minX + pick(-s.width + 60...base.width - 60), y: base.minY - s.height)
                }
                let r = CGRect(origin: origin, size: s)
                if !full.contains(where: { $0.insetBy(dx: 1, dy: 1).intersects(r) }) { full.append(r) }
            }
            // A menu bar on each, the Dock along the bottom of one of them.
            let dock = Int.random(in: 0..<full.count, using: &rng)
            let visible = full.enumerated().map { i, f in
                CGRect(x: f.minX, y: f.minY + (i == dock ? 90 : 0), width: f.width, height: f.height - 33 - (i == dock ? 90 : 0))
            }
            let w = world(visible, full: full)
            let spots = w.movementScreens
            for _ in 0..<40 {
                let area = spots.randomElement(using: &rng)!
                let p = CGPoint(x: area.minX + pick(0...max(0, area.width)), y: area.minY + pick(0...max(0, min(area.height, Bool.random(using: &rng) ? 120 : 2000))))
                let r = drop(at: p, in: w)
                XCTAssertNotNil(r.seconds, "layout \(layout) \(visible): never landed from \(p)")
                XCTAssertLessThanOrEqual(r.falls, 2, "layout \(layout) \(visible): kept starting to fall from \(p)")
                if r.seconds == nil { return }
            }
        }
    }

    /// On the way up to a higher display it's between floors for a moment. Pulling it back there made it hop in
    /// place at the wall forever.
    func testJumpsUpToAHigherDisplayNextDoor() {
        var tried = 0
        for step in stride(from: CGFloat(10), through: 400, by: 10) {
            let screens = [CGRect(x: 0, y: 0, width: 1728, height: 1084), CGRect(x: 1728, y: step, width: 1920, height: 1080)]
            let w = world(screens, full: screens)
            let body = Body(position: CGPoint(x: 1500, y: w.segments[0].y))
            guard let floor = w.segment(under: body.position), w.crossing(from: floor, direction: 1, maxJumpUp: body.config.maxJumpUp) != nil
            else { continue }
            tried += 1
            var jumps = 0, t = 0.0, wasGrounded = true
            while t < 10, !(body.mode == .grounded && body.position.x > 1760) {
                body.keepOnScreen(w)
                if body.mode == .grounded { body.walk(direction: 1, speed: body.config.runSpeed) }
                body.step(dt: 1.0 / 60, world: w)
                body.keepOnScreen(w)
                if wasGrounded, body.mode == .airborne { jumps += 1 }
                wasGrounded = body.mode == .grounded
                t += 1.0 / 60
            }
            XCTAssertLessThan(t, 10, "never got up a step of \(step)")
            XCTAssertLessThanOrEqual(jumps, 1, "a step of \(step)")
        }
        XCTAssertGreaterThan(tried, 20)
    }
}
