import XCTest
@testable import CorgiCore

final class LoopBreakTests: XCTestCase {
    private func wait(_ elapsed: TimeInterval, _ pictures: [Int], parts: Int = 1) -> TimeInterval {
        LoopBreak.wait(elapsed: elapsed, reel: Reel(pictures: pictures, frameTime: 0.1), parts: parts) ?? .nan
    }

    func testLeavesAtTheEndOfTheCycle() {
        XCTAssertEqual(wait(0.25, [0, 1, 2, 3, 4]), 0.25, accuracy: 1e-9)
        XCTAssertEqual(wait(1.25, [0, 1, 2, 3, 4]), 0.25, accuracy: 1e-9)
    }

    func testAWalkStopsOnItsNextFootfall() {
        XCTAssertEqual(wait(0.15, [0, 1, 2, 3, 4, 5], parts: 2), 0.15, accuracy: 1e-9)
        XCTAssertEqual(wait(0.45, [0, 1, 2, 3, 4, 5], parts: 2), 0.15, accuracy: 1e-9)
    }

    func testLeavesWhenTheFirstPictureComesBack() {
        XCTAssertEqual(wait(0.15, [0, 1, 2, 0, 3, 4, 5, 6]), 0.15, accuracy: 1e-9)
        XCTAssertEqual(wait(0.55, [0, 1, 2, 3, 4, 5, 0, 0]), 0.05, accuracy: 1e-9)
    }

    func testLeavesRightAwayWhileTheFirstPictureShows() {
        XCTAssertEqual(wait(0.15, [0, 0, 0, 1, 2, 0, 0]), 0)
        XCTAssertEqual(wait(0.65, [0, 0, 0, 1, 2, 0, 0]), 0)
    }

    func testNothingToWaitForWithoutALoop() {
        XCTAssertNil(LoopBreak.wait(elapsed: 1, reel: Reel(pictures: [], frameTime: 0.1), parts: 1))
        XCTAssertNil(LoopBreak.wait(elapsed: 1, reel: Reel(pictures: [0, 1], frameTime: 0.1), parts: 0))
    }

    func testFramesOfDifferentLengths() {
        let reel = Reel(pictures: [0, 1, 2, 0], times: [1, 0.2, 0.3, 0.5])
        XCTAssertEqual(LoopBreak.wait(elapsed: 0.9, reel: reel, parts: 1), 0)
        XCTAssertEqual(LoopBreak.wait(elapsed: 1.1, reel: reel, parts: 1) ?? .nan, 0.4, accuracy: 1e-9)
        XCTAssertEqual(LoopBreak.wait(elapsed: 1.7, reel: reel, parts: 1), 0)
    }
}
