#if canImport(AppKit)
import XCTest
import AppKit
import SpriteKit
@testable import DesktopPet

final class OverlayRestTests: XCTestCase {
    /// Never put on the screen, so there's nothing to see while this runs.
    func testARestingDisplayIsASpeckAndWakesUpWhole() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let overlay = OverlayWindow(screen: screen)
        XCTAssertEqual(overlay.skView.frame.size, screen.frame.size)
        XCTAssertEqual(overlay.scene.size, screen.frame.size)

        overlay.isResting = true
        XCTAssertEqual(overlay.skView.frame, CGRect(x: 0, y: 0, width: 16, height: 16))
        XCTAssertEqual(overlay.frame, screen.frame, "the window stays, only what it draws into goes")

        overlay.isResting = false
        XCTAssertEqual(overlay.skView.frame, CGRect(origin: .zero, size: screen.frame.size))
        XCTAssertEqual(overlay.scene.size, screen.frame.size)
        let place = overlay.scene.convertPoint(toView: CGPoint(x: 300, y: 100))
        XCTAssertEqual(place.x, 300, accuracy: 0.01, "same corner as before")
        XCTAssertEqual(place.y, 100, accuracy: 0.01)
    }
}
#endif
