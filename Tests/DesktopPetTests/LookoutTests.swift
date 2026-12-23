#if canImport(AppKit)
import AppKit
import CorgiCore
import XCTest
@testable import DesktopPet

final class LookoutTests: XCTestCase {
    /// macOS takes its time to answer: the pet isn't kept waiting, and it hears about it when the answer is in.
    func testItDoesNotWaitForMacOS() {
        let window = WindowInfo(id: 7, frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let lookout = Lookout(read: { _ in
            Thread.sleep(forTimeInterval: 0.3)
            return .init(windows: [window], idleSeconds: 12)
        }, desktops: {
            Thread.sleep(forTimeInterval: 0.3)
            return ["MAIN": 2]
        })
        let seen = expectation(description: "seen"), desktops = expectation(description: "desktops")
        let start = CACurrentMediaTime()
        lookout.look { seen.fulfill() }
        lookout.desktops {
            XCTAssertEqual($0, ["MAIN": 2])
            desktops.fulfill()
        }
        XCTAssertLessThan(CACurrentMediaTime() - start, 0.1)
        XCTAssertTrue(lookout.visibleWindows().isEmpty)
        wait(for: [seen, desktops], timeout: 5)
        XCTAssertEqual(lookout.visibleWindows(), [window])
        XCTAssertEqual(lookout.latest.idleSeconds, 12)
    }

    /// Asked many times during one slow look, it looks once more and not once for each.
    func testItLooksOnceMoreWhenAskedMeanwhile() {
        let looks = Counter()
        let lookout = Lookout(read: { _ in
            Thread.sleep(forTimeInterval: 0.1)
            return .init(windows: [], idleSeconds: TimeInterval(looks.next()))
        }, desktops: { [:] })
        let twice = expectation(description: "twice")
        twice.expectedFulfillmentCount = 2
        for _ in 0..<5 { lookout.look { twice.fulfill() } }
        wait(for: [twice], timeout: 5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(lookout.latest.idleSeconds, 2)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func next() -> Int {
            lock.lock()
            defer { lock.unlock() }
            n += 1
            return n
        }
    }
}
#endif
