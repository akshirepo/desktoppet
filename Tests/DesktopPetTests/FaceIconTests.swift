#if canImport(AppKit)
import AppKit
import XCTest
@testable import DesktopPet

final class FaceIconTests: XCTestCase {
    override func setUp() {
        Resources.root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets")
    }

    /// The menu bar tints the icon, so only where there's ink counts. `FACES=/tmp/faces` keeps the pictures.
    func testEveryFaceDrawsAndSleepShows() throws {
        for sheep in [true, false] {
            let awake = try ink(sheep: sheep, asleep: false), asleep = try ink(sheep: sheep, asleep: true)
            for face in [awake, asleep] {
                let covered = Double(face.filter { $0 > 127 }.count) / Double(face.count)
                XCTAssertGreaterThan(covered, 0.25)
                XCTAssertLessThan(covered, 0.75)
            }
            XCTAssertGreaterThan(zip(awake, asleep).filter { abs(Int($0) - Int($1)) > 127 }.count, 15, "closed eyes show at this size")
        }
    }

    /// How opaque each pixel is at the size it has in the menu bar of a Retina display.
    private func ink(sheep: Bool, asleep: Bool) throws -> [UInt8] {
        let icon = try XCTUnwrap(Doodles.face(sheep: sheep, asleep: asleep))
        XCTAssertTrue(icon.isTemplate)
        XCTAssertEqual(icon.size, NSSize(width: 18, height: 18))
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = icon.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(origin: .zero, size: icon.size))
        NSGraphicsContext.restoreGraphicsState()
        if let folder = ProcessInfo.processInfo.environment["FACES"] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(folder)/\(sheep ? "sheep" : "corgi")\(asleep ? "-asleep" : "").png"))
        }
        return (0..<36 * 36).map { UInt8((rep.colorAt(x: $0 % 36, y: $0 / 36)?.alphaComponent ?? 0) * 255) }
    }
}
#endif
