import XCTest
@testable import CorgiCore

final class GlanceTests: XCTestCase {
    private let eyes = CGPoint(x: 500, y: 60)

    private func path(_ points: [CGPoint], facingRight: Bool = true, still: Bool = true) -> Toward? {
        var glance = Glance()
        if still { for _ in 0..<60 { _ = glance.watch(points[0], eyes: eyes, facingRight: facingRight, dt: 1.0 / 30) } }
        return points.dropFirst().compactMap { glance.watch($0, eyes: eyes, facingRight: facingRight, dt: 1.0 / 30) }.first
    }

    func testLooksTowardsTheSideYouComeByOn() {
        let left = [CGPoint(x: 100, y: 90), CGPoint(x: 200, y: 90), CGPoint(x: 300, y: 90)]
        XCTAssertEqual(path(left), .left)
        XCTAssertEqual(path(left, facingRight: false), .right)
        XCTAssertEqual(path([CGPoint(x: 900, y: 90), CGPoint(x: 700, y: 90)]), .right)
        XCTAssertEqual(path([CGPoint(x: 500, y: 600), CGPoint(x: 520, y: 400)]), .up)
    }

    func testIgnoresTheMouseFarAwayBarelyMovingOrNeverStill() {
        XCTAssertNil(path([CGPoint(x: 100, y: 900), CGPoint(x: 900, y: 1000)]))
        XCTAssertNil(path([CGPoint(x: 300, y: 90), CGPoint(x: 310, y: 90)]))
        XCTAssertNil(path([CGPoint(x: 300, y: 90), CGPoint(x: 400, y: 90)], still: false))
    }
}
