import XCTest
@testable import CorgiCore

final class FramePlayerTests: XCTestCase {
    private typealias Player = FramePlayer<String>
    private func take(_ name: String, _ pictures: [Int]) -> Player.Take { .init(name, Reel(pictures: pictures, frameTime: 0.1)) }

    func testALoopAsksForWhatComesNext() {
        let player = Player()
        var asked = 0
        let base = take("breath", [0, 1, 2]), act = take("blink", [5, 6])
        player.loop(base) { asked += 1; return asked == 1 ? act : base }
        player.advance(0.25)
        XCTAssertEqual(player.picture, 2)
        player.advance(0.1)
        XCTAssertEqual(player.take?.art, "blink")
        XCTAssertEqual(player.picture, 5)
        player.advance(0.2)
        XCTAssertEqual(player.take?.art, "breath")
        XCTAssertEqual(asked, 2)
    }

    func testAnEmptierBowlWaitsForTheMouthfulToEnd() {
        let player = Player()
        let full = take("full bowl", [0, 1, 2]), half = take("half bowl", [0, 1, 2])
        player.loop(full) { full }
        player.advance(0.15)
        player.thenLoop { half }
        XCTAssertEqual(player.take?.art, "full bowl")
        XCTAssertEqual(player.picture, 1)
        player.advance(0.2)
        XCTAssertEqual(player.take?.art, "half bowl")
        player.advance(0.3)
        XCTAssertEqual(player.take?.art, "half bowl")
    }

    func testTimeLeftOverCarriesIntoTheNextFrame() {
        let player = Player()
        let base = take("walk", [0, 1, 2, 3])
        player.loop(base) { base }
        for _ in 0..<31 { player.advance(1.0 / 30) }        // just over a second at 30 fps is ten frames of 0.1 s
        XCTAssertEqual(player.picture, 2)
    }

    func testAOneShotEndsOnItsLastPictureAndSaysSoOnce() {
        let player = Player()
        var done = 0
        player.once(take("land", [0, 1, 2])) { done += 1 }
        player.advance(0.29)
        XCTAssertEqual(done, 0)
        player.advance(0.05)
        XCTAssertEqual(done, 1)
        XCTAssertEqual(player.picture, 2)
        player.advance(5)
        XCTAssertEqual(done, 1)
        XCTAssertEqual(player.picture, 2)
    }

    func testWhatTheEndPutsOnStaysOn() {
        let player = Player()
        let loop = take("sit", [7, 8])
        player.once(take("sitting down", [0, 1])) { player.loop(loop) { loop } }
        player.advance(0.5)
        XCTAssertEqual(player.take?.art, "sit")
        XCTAssertEqual(player.picture, 7)
    }

    func testPuttingSomethingElseOnCancelsTheEnd() {
        let player = Player()
        var done = 0
        player.once(take("wiggle", [0, 1])) { done += 1 }
        let loop = take("run", [3])
        player.loop(loop) { loop }
        player.advance(3)
        XCTAssertEqual(done, 0)
    }

    func testASlowWalkHasSlowLegs() {
        let player = Player()
        let base = take("walk", [0, 1, 2, 3])
        player.loop(base) { base }
        player.speed = 0.5
        player.advance(0.35)
        XCTAssertEqual(player.picture, 1)
        XCTAssertEqual(player.timeToBreak(parts: 1) ?? .nan, 0.45, accuracy: 1e-9)
    }

    func testAnEasedMoveTakesAsLongButLingersAtTheEnds() {
        let reel = Reel(pictures: Array(0..<10), frameTime: 0.05), eased = reel.eased()
        XCTAssertEqual(eased.duration, reel.duration, accuracy: 1e-9)
        XCTAssertGreaterThan(eased.times[0], 0.07)
        XCTAssertLessThan(eased.times[5], 0.03)
    }

    func testOnlyHeldPosesStretch() {
        let reel = Reel(pictures: [0, 1, 1, 1, 1, 2, 3, 3], frameTime: 0.1).loosened(holdsOf: 4) { 2 }
        XCTAssertEqual(reel.times, [0.1, 0.2, 0.2, 0.2, 0.2, 0.1, 0.1, 0.1])
    }
}
