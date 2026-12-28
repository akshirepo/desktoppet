#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit
import UniformTypeIdentifiers
import XCTest
@testable import DesktopPet

/// Your own GIFs on the pet's TV.
final class TVScreenTests: XCTestCase {
    private var packs: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/Packs")
    }

    /// A GIF that's red on the left and blue on the right.
    private func gif(_ url: URL, frames: Int, delay: Double) throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 64, height: 45, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 45))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 32, y: 0, width: 32, height: 45))
        let image = try XCTUnwrap(ctx.makeImage())
        let out = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil))
        for _ in 0..<frames {
            CGImageDestinationAddImage(out, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(out))
    }

    private func run(_ b: FrameSequenceBackend, _ seconds: Double) {
        let body = Body(position: .zero)
        for _ in 0..<Int(seconds * 30) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            b.advance(dt: 1.0 / 30, body: body)
        }
    }

    private func screen(of b: FrameSequenceBackend) throws -> SKSpriteNode { try XCTUnwrap(b.spriteNode.children.first as? SKSpriteNode) }

    /// Red, green and blue at a place on the texture, from its top left.
    private func color(_ node: SKSpriteNode, _ x: Int, _ y: Int) throws -> [UInt8] {
        let image = try XCTUnwrap(node.texture?.cgImage())
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return pixel
    }

    func testItPlaysAShowWhenTheTVComesOnTheRightWayRoundWhicheverWayThePetFaces() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try gif(folder.appendingPathComponent("a.gif"), frames: 20, delay: 0.1)
        for pack in ["SheepPack", "CorgiPack"] {
            let b = try FrameSequenceBackend(packURL: packs.appendingPathComponent(pack), shows: folder)
            run(b, 1)
            XCTAssertTrue(try screen(of: b).isHidden, "nothing to see while it just stands there")
            XCTAssertNil(b.tv)
            b.play(.watch)
            run(b, 0.5)
            let node = try screen(of: b), image = try XCTUnwrap(node.texture?.cgImage())
            XCTAssertFalse(node.isHidden, pack)
            let middle = image.height / 2
            XCTAssertEqual(try color(node, 2, middle)[0], 255, "\(pack): red on the left")
            XCTAssertEqual(try color(node, image.width - 3, middle)[2], 255)
            let right = try XCTUnwrap(b.tv)
            XCTAssertGreaterThan(right.minX, 0)
            b.setFacing(right: false)
            run(b, 0.2)
            // The whole pet is mirrored, so on the texture it's the other way round.
            XCTAssertEqual(try color(node, 2, middle)[2], 255)
            XCTAssertEqual(try XCTUnwrap(b.tv).maxX, -right.minX, accuracy: 0.01)
            // Two seconds, and then what's always on.
            run(b, 2)
            XCTAssertTrue(node.isHidden)
            b.zap()
            run(b, 0.1)
            XCTAssertFalse(node.isHidden, "snow")
            run(b, 0.6)
            XCTAssertFalse(node.isHidden, "and the next show")
            b.play(.sit)
            run(b, 0.1)
            XCTAssertTrue(node.isHidden)
        }
    }

    func testTheSlantedFrameStaysInFront() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try gif(folder.appendingPathComponent("a.gif"), frames: 20, delay: 0.1)
        let b = try FrameSequenceBackend(packURL: packs.appendingPathComponent("SheepPack"), shows: folder)
        run(b, 0.5)
        b.play(.watch)
        run(b, 0.3)
        let node = try screen(of: b)
        XCTAssertEqual(try color(node, 0, 0)[3], 0)
        XCTAssertEqual(try color(node, 0, 44)[3], 0)
        XCTAssertEqual(try color(node, 63, 0)[3], 255)
        XCTAssertEqual(try color(node, 63, 44)[3], 255)
    }

    func testWithoutAFolderOrWithRubbishInItNothingIsLaidOver() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("not a picture".utf8).write(to: folder.appendingPathComponent("a.gif"))
        try Data("notes".utf8).write(to: folder.appendingPathComponent("readme.txt"))
        for shows in [nil, folder, folder.appendingPathComponent("missing")] {
            let b = try FrameSequenceBackend(packURL: packs.appendingPathComponent("SheepPack"), shows: shows)
            run(b, 0.5)
            b.play(.watch)
            run(b, 0.5)
            XCTAssertTrue(try screen(of: b).isHidden)
        }
    }
}
#endif
