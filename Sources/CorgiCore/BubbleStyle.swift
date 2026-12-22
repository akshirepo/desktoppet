import Foundation

/// How the pet's speech bubbles look: a theme and a font, picked in the menu.
public struct BubbleStyle: Codable, Equatable {
    public var theme: BubbleTheme
    public var font: BubbleFont

    public init(theme: BubbleTheme = .lavender, font: BubbleFont = .fredoka) {
        self.theme = theme
        self.font = font
    }

    /// A theme or font this version doesn't know falls back to the usual one, without losing the other.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(theme: (try? c.decodeIfPresent(BubbleTheme.self, forKey: .theme)) ?? .lavender,
                  font: (try? c.decodeIfPresent(BubbleFont.self, forKey: .font)) ?? .fredoka)
    }
}

public enum BubbleTheme: String, Codable, CaseIterable {
    case lavender, strawberry, peach, butter, mint, sky, midnight, cloud, comic, pixel

    public enum Shape {
        /// A rounded sticker with two dots leading down to the pet.
        case puffy
        /// The same with a scalloped edge.
        case cloud
        /// A box with a pointed tail and a hard shadow.
        case comic
        /// Stair-step corners and tail.
        case pixel
    }

    public var displayName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    public var shape: Shape {
        switch self {
        case .cloud: return .cloud
        case .comic: return .comic
        case .pixel: return .pixel
        default: return .puffy
        }
    }

    /// 0xRRGGBB.
    public var fill: UInt32 {
        switch self {
        case .lavender: return 0xE8DEFF
        case .strawberry: return 0xFFD3E0
        case .peach: return 0xFFDDC4
        case .butter: return 0xFFF0B8
        case .mint: return 0xCDF2DC
        case .sky: return 0xCFE8FF
        case .midnight: return 0x2F2B52
        case .cloud, .comic: return 0xFFFFFF
        case .pixel: return 0xFFF7E3
        }
    }

    public var border: UInt32 {
        switch self {
        case .midnight: return 0xBFB0F5
        case .cloud: return 0xBCD0EE
        case .comic: return 0x1F1B24
        case .pixel: return 0x43365A
        default: return 0xFFFFFF
        }
    }

    public var text: UInt32 {
        switch self {
        case .lavender: return 0x4A4054
        case .strawberry: return 0x6B2C44
        case .peach: return 0x6A3C24
        case .butter: return 0x5C4420
        case .mint: return 0x27503F
        case .sky: return 0x274566
        case .midnight: return 0xF4EFFF
        case .cloud: return 0x47506B
        case .comic: return 0x1F1B24
        case .pixel: return 0x43365A
        }
    }
}

/// The fonts in Assets/Fonts, all under the SIL Open Font License.
public enum BubbleFont: String, Codable, CaseIterable {
    case fredoka, dynaPuff, sniglet, nunito, comicNeue, patrickHand, caveat, pixelify

    /// What the font calls itself.
    public var family: String {
        switch self {
        case .fredoka: return "Fredoka"
        case .dynaPuff: return "DynaPuff"
        case .sniglet: return "Sniglet"
        case .nunito: return "Nunito"
        case .comicNeue: return "Comic Neue"
        case .patrickHand: return "Patrick Hand"
        case .caveat: return "Caveat"
        case .pixelify: return "Pixelify Sans"
        }
    }

    public var file: String { family.replacingOccurrences(of: " ", with: "") + ".ttf" }

    /// Points, set so that every font looks about as big as the others.
    public var size: Double {
        switch self {
        case .fredoka, .nunito: return 11
        case .dynaPuff: return 10.5
        case .sniglet: return 11
        case .comicNeue: return 11.5
        case .patrickHand: return 13
        case .caveat: return 14.5
        case .pixelify: return 11.5
        }
    }

    /// The setting of its weight dial, for the fonts that come as one file with a dial.
    public var weight: Int? {
        switch self {
        case .fredoka: return 600
        case .dynaPuff: return 500
        case .nunito: return 800
        case .caveat: return 700
        case .pixelify: return 500
        case .sniglet, .comicNeue, .patrickHand: return nil
        }
    }
}

public enum BubbleText {
    /// `text` on one line if it fits `width`, else on two, broken where they come out most alike. So no word is left
    /// alone on the second line, and nothing is cut off in a wide font.
    public static func lines(_ text: String, width: Double, measure: (String) -> Double) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1, measure(text) > width else { return [text] }
        let breaks = (1..<words.count).map { [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")] }
        return breaks.min { a, b in a.map(measure).max()! < b.map(measure).max()! }!
    }
}
