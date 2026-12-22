#if canImport(AppKit)
import AppKit
import SpriteKit
import XCTest
import CorgiCore
@testable import DesktopPet

final class BubblesTests: XCTestCase {
    override func setUp() {
        Resources.root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets")
    }

    func testEveryFontLoads() {
        for font in BubbleFont.allCases { XCTAssertEqual(Bubbles.font(font).familyName, font.family) }
    }

    /// The longest lines stay small enough to sit above the pet, whatever the font.
    func testEveryLineFitsInEveryFont() throws {
        struct File: Decodable { struct Category: Decodable { let corgi, sheep: [String] }; let categories: [Category] }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: XCTUnwrap(Resources.url("Bubbles/messages.json"))))
        for font in BubbleFont.allCases {
            for line in file.categories.flatMap({ $0.corgi + $0.sheep }) {
                let words = line.replacingOccurrences(of: "{name}", with: "Office").replacingOccurrences(of: "{time}", with: "30 min")
                let size = Bubbles.speech(words, icon: "star", style: BubbleStyle(font: font)).calculateAccumulatedFrame()
                XCTAssertLessThan(size.width, 160, "\(font): \(words)")
                XCTAssertLessThan(size.height, 60, "\(font): \(words)")
            }
        }
    }

    func testTheMenuTicksWhatsOnAndChangesOneThingAtATime() throws {
        var style = BubbleStyle(theme: .mint, font: .caveat)
        var menu: NSMenu { PetMenu.bubbleMenu(style) { style = $0 } }
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["Mint", "Caveat"])
        XCTAssertEqual(menu.items.count, BubbleTheme.allCases.count + BubbleFont.allCases.count + 2)
        for title in ["Pixel", "Nunito"] {
            let now = menu, item = try XCTUnwrap(now.item(withTitle: title))
            _ = item.target?.perform(item.action)          // what a click does; NSMenu needs a running app for it
        }
        XCTAssertEqual(style, BubbleStyle(theme: .pixel, font: .nunito))
    }

    /// `BUBBLE_SHEET=/tmp/bubbles.png swift test --filter BubblesTests` draws every theme and font to look at.
    func testDrawTheSheet() throws {
        guard let path = ProcessInfo.processInfo.environment["BUBBLE_SHEET"] else { throw XCTSkip("no BUBBLE_SHEET") }
        let scale: CGFloat = 3, cell = CGSize(width: 160, height: 74), columns = 5
        let samples: [(String, String?, String, BubbleStyle)] =
            BubbleTheme.allCases.map { ($0.displayName, "hearts", "Office is back! Phew ♡", BubbleStyle(theme: $0)) }
            + BubbleFont.allCases.map { ($0.family, "star", "Could I have a snack, please?", BubbleStyle(font: $0)) }
            + [("Pixel, Pixelify Sans", "exclamation", "Snack break?", BubbleStyle(theme: .pixel, font: .pixelify)),
               ("Comic, Comic Neue", "exclamation", "Snack break?", BubbleStyle(theme: .comic, font: .comicNeue))]
        let view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        view.allowsTransparency = true
        let rows = (samples.count + columns - 1) / columns
        let size = CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                              bytesPerRow: 0, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        for (i, (name, icon, text, style)) in samples.enumerated() {
            let origin = CGPoint(x: CGFloat(i % columns) * cell.width, y: size.height - CGFloat(i / columns + 1) * cell.height)
            let back: [CGFloat] = [0.93, 0.62, 0.2]
            context.setFillColor(gray: back[i / columns % 3], alpha: 1)
            context.fill(CGRect(origin: origin, size: cell))
            let big = SKNode(), bubble = Bubbles.speech(text, icon: icon, style: style, tailRight: i % 4 == 3)
            bubble.setScale(scale)
            big.addChild(bubble)
            let frame = big.calculateAccumulatedFrame()
            let image = try XCTUnwrap(view.texture(from: big)?.cgImage())
            let drawn = CGSize(width: frame.width / scale, height: frame.height / scale)
            context.draw(image, in: CGRect(x: origin.x + (cell.width - drawn.width) / 2, y: origin.y + 18, width: drawn.width, height: drawn.height))
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (name as NSString).draw(at: CGPoint(x: origin.x + 6, y: origin.y + 2), withAttributes: [
                .font: NSFont.systemFont(ofSize: 9), .foregroundColor: back[i / columns % 3] > 0.5 ? NSColor.black : NSColor.white])
            Bubbles.swatch(style.theme).draw(in: CGRect(x: origin.x + cell.width - 30, y: origin.y + 1, width: 24, height: 18))
            NSGraphicsContext.current = nil
        }
        let out = try XCTUnwrap(CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(out, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(out))
    }
}
#endif
