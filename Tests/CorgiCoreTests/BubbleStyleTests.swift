import XCTest
@testable import CorgiCore

final class BubbleStyleTests: XCTestCase {
    /// Lettering has to be readable on its bubble (the usual 4.5:1), and the border has to show against one side.
    func testEveryThemeIsReadable() {
        for theme in BubbleTheme.allCases {
            XCTAssertGreaterThan(contrast(theme.text, theme.fill), 6, theme.rawValue)
            XCTAssertNotEqual(theme.border, theme.fill, theme.rawValue)
        }
    }

    func testEveryFontIsBundledWithItsLicense() {
        let fonts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets/Fonts")
        for font in BubbleFont.allCases {
            let license = font.file.replacingOccurrences(of: ".ttf", with: "-OFL.txt")
            for file in [font.file, license] {
                XCTAssertTrue(FileManager.default.fileExists(atPath: fonts.appendingPathComponent(file).path), file)
            }
        }
    }

    func testAnUnknownThemeKeepsTheFont() throws {
        let style = try JSONDecoder().decode(BubbleStyle.self, from: Data(#"{"theme":"plaid","font":"caveat"}"#.utf8))
        XCTAssertEqual(style, BubbleStyle(theme: .lavender, font: .caveat))
    }

    func testLinesBreakWhereTheyComeOutAlike() {
        func lines(_ text: String) -> [String] { BubbleText.lines(text, width: 16) { Double($0.count) } }
        XCTAssertEqual(lines("Snack break?"), ["Snack break?"])
        XCTAssertEqual(lines("Oh no, the office ran out"), ["Oh no, the", "office ran out"])
        XCTAssertEqual(lines("Hellooooooooooooooooooo"), ["Hellooooooooooooooooooo"])
        XCTAssertEqual(lines(""), [""])
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func luminance(_ rgb: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let v = Double(rgb >> shift & 0xFF) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
