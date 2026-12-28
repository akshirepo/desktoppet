#if canImport(AppKit)
import XCTest
@testable import CorgiCore
@testable import DesktopPet

final class PowerWatchTests: XCTestCase {
    func testReadsTheBattery() throws {
        let battery = try XCTUnwrap(PowerWatch.read(), "this Mac has none")
        XCTAssertTrue((0...100).contains(battery.percent), "\(battery)")
        print("MEASURE battery: \(battery)")
        let watch = PowerWatch()
        XCTAssertNil(watch.battery)
        watch.start()
        XCTAssertEqual(watch.battery, battery)
        watch.pretend(Battery(percent: 8, isPluggedIn: false), for: 60)
        XCTAssertEqual(watch.battery?.percent, 8)
        watch.pretend(Battery(percent: 8, isPluggedIn: false), for: -1)
        XCTAssertEqual(watch.battery, battery)
    }
}
#endif
