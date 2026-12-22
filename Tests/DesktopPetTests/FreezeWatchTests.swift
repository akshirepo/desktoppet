#if canImport(AppKit)
import XCTest
@testable import DesktopPet

final class FreezeWatchTests: XCTestCase {
    private final class Told: @unchecked Sendable { var lines: [String] = [] }

    func testItNamesTheCallTheMainThreadIsStuckIn() throws {
        #if !arch(arm64)
        throw XCTSkip("reads the stack on Apple silicon only")
        #endif
        let told = Told()
        let watch = FreezeWatch { told.lines.append($0) }
        for _ in 0..<10 { watch.tick(); usleep(30_000) }
        XCTAssertEqual(told.lines, [], "a pet that ticks isn't frozen")
        watch.tick()
        usleep(600_000)
        watch.tick()
        usleep(150_000)
        XCTAssertEqual(told.lines.count, 1, "once per freeze")
        print("MEASURE", told.lines.first ?? "")
        XCTAssertTrue(told.lines.first?.contains("semwait") == true || told.lines.first?.contains("sleep") == true)
        XCTAssertTrue(told.lines.first?.contains("testItNamesTheCall") == true)
    }
}
#endif
