#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// The pet's speech and thought bubbles, drawn in the theme and font picked in the menu.
enum Bubbles {
    static let nodeName = "bubble"

    // MARK: - Making one

    /// A bubble fitted to `text`, with the line's icon in front of the words. The pet is at the origin and the bubble
    /// opens to the right of it, or to the left with `tailRight` (for a pet near the right edge).
    static func speech(_ text: String, icon: String?, style: BubbleStyle, tailRight: Bool = false) -> SKNode {
        let font = font(style.font), color = NSColor(style.theme.text)
        func words(_ s: String) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]) }
        func width(_ s: String) -> Double { Double(words(s).size().width) }

        let lines = BubbleText.lines(text, width: 104, measure: width)
        let textWidth = ceil(lines.map(width).max() ?? 0)
        let mark = icon.flatMap { Doodles.texture($0, pixel: style.theme.shape == .pixel) }
        let iconWidth: CGFloat = mark == nil ? 0 : 15, pitch: CGFloat = 13.5
        let pad = padding(style.theme.shape)
        let size = CGSize(width: textWidth + iconWidth + pad.width * 2, height: pitch * CGFloat(lines.count) + pad.height * 2)
        let (node, box) = bubble(style.theme, size: size, tailRight: tailRight)

        for (i, line) in lines.enumerated() {
            let label = SKLabelNode(attributedText: words(line))
            label.horizontalAlignmentMode = .center
            label.verticalAlignmentMode = .baseline
            // Centered on its capitals, so it sits right whatever room the font keeps above and below them.
            let middle = box.midY + pitch * (CGFloat(lines.count - 1) / 2 - CGFloat(i))
            label.position = CGPoint(x: box.midX + iconWidth / 2, y: middle - font.capHeight / 2)
            label.zPosition = 1
            node.addChild(label)
        }
        if let mark {
            let sprite = SKSpriteNode(texture: mark, size: CGSize(width: 13, height: 13))
            sprite.position = CGPoint(x: box.midX - (textWidth + iconWidth) / 2 + 5, y: box.midY)
            sprite.zPosition = 1
            node.addChild(sprite)
        }
        return node
    }

    /// A small bubble with just a need's icon in it. Says `fallback` if the icon is missing.
    static func thought(icon: String, fallback: String, style: BubbleStyle) -> SKNode {
        guard let texture = Doodles.texture(icon, pixel: style.theme.shape == .pixel) else {
            return speech(fallback, icon: nil, style: style)
        }
        let (node, box) = bubble(style.theme, size: CGSize(width: 28, height: 28), tailRight: false)
        let symbol = SKSpriteNode(texture: texture, size: CGSize(width: 16, height: 16))
        symbol.position = CGPoint(x: box.midX, y: box.midY)
        symbol.zPosition = 1
        node.addChild(symbol)
        return node
    }

    // MARK: - Showing it

    /// Pops a bubble in above the pet with a little bounce, holds it, and fades it out.
    static func show(_ bubble: SKNode, on node: SKNode, height: CGFloat, hold: TimeInterval, delay: TimeInterval) {
        bubble.position = CGPoint(x: 0, y: height + 2)
        bubble.zPosition = 50
        bubble.alpha = 0
        bubble.setScale(0.6)
        bubble.name = nodeName
        node.addChild(bubble)
        bubble.run(.sequence([
            .wait(forDuration: delay),
            replaceOthers(bubble, on: node),
            .group([.fadeIn(withDuration: 0.12), .sequence([.scale(to: 1.1, duration: 0.14), .scale(to: 1, duration: 0.1)])]),
            .wait(forDuration: hold),
            .fadeOut(withDuration: 0.3),
            .removeFromParent(),
        ]))
    }

    /// One bubble at a time: when a new one appears, whatever is showing fades out quickly.
    /// Bubbles still waiting on their delay are left alone.
    private static func replaceOthers(_ bubble: SKNode, on node: SKNode) -> SKAction {
        .run { [weak bubble, weak node] in
            guard let bubble, let node else { return }
            for other in node.children where other.name == nodeName && other !== bubble && other.alpha > 0 {
                other.name = nil
                other.removeAllActions()
                other.run(.sequence([.fadeOut(withDuration: 0.12), .removeFromParent()]))
            }
        }
    }

    // MARK: - Shapes

    /// How far the box starts to the side of the pet, and how far above it.
    private static let side: CGFloat = 14, lift: CGFloat = 9
    /// The size of a "pixel".
    private static let block: CGFloat = 3

    private static func padding(_ shape: BubbleTheme.Shape) -> CGSize {
        switch shape {
        case .puffy: return CGSize(width: 10, height: 6)
        case .cloud: return CGSize(width: 14, height: 9)
        case .comic: return CGSize(width: 9, height: 6)
        case .pixel: return CGSize(width: 11, height: 7)
        }
    }

    /// An empty bubble of `size` (a pixel one is rounded up to whole blocks), and where its box is.
    private static func bubble(_ theme: BubbleTheme, size: CGSize, tailRight: Bool) -> (SKNode, CGRect) {
        var size = size
        if theme.shape == .pixel {
            size = CGSize(width: ceil(size.width / block) * block, height: ceil(size.height / block) * block)
        }
        let box = CGRect(x: tailRight ? side - size.width : -side, y: lift, width: size.width, height: size.height)
        let path = outline(theme.shape, box: box, tailRight: tailRight)
        let node = SKNode()
        func layer(_ fill: NSColor, _ stroke: NSColor, _ width: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0, z: CGFloat) {
            let shape = SKShapeNode(path: path)
            shape.fillColor = fill
            shape.strokeColor = stroke
            shape.lineWidth = width
            shape.lineJoin = theme.shape == .pixel ? .miter : .round
            shape.isAntialiased = true
            shape.position = CGPoint(x: dx, y: dy)
            shape.zPosition = z
            node.addChild(shape)
        }
        let shade = NSColor(srgbRed: 0.2, green: 0.16, blue: 0.3, alpha: 1)
        let fill = NSColor(theme.fill), border = NSColor(theme.border)
        // Around the border a faint line of the opposite brightness, so the bubble holds up on any background.
        switch theme.shape {
        case .puffy, .cloud:
            layer(shade.withAlphaComponent(0.16), .clear, 0, dy: -2, z: -0.3)
            layer(.clear, shade.withAlphaComponent(0.28), 4.6, z: -0.2)
            layer(fill, border, 2.6, z: -0.1)
        case .comic, .pixel:
            layer(shade.withAlphaComponent(0.35), .clear, 0, dx: 2.5, dy: -2.5, z: -0.3)
            layer(.clear, NSColor(white: 1, alpha: 0.6), 4, z: -0.2)
            layer(fill, border, 2, z: -0.1)
        }
        if theme.shape == .puffy {
            let shine = SKShapeNode(ellipseOf: CGSize(width: min(12, size.width * 0.3), height: 3))
            shine.fillColor = NSColor(white: 1, alpha: theme == .midnight ? 0.3 : 0.65)
            shine.strokeColor = .clear
            shine.position = CGPoint(x: box.minX + corner(box) + 3, y: box.maxY - 4.5)
            node.addChild(shine)
        }
        return (node, box)
    }

    private static func corner(_ box: CGRect) -> CGFloat { min(13, box.height / 2) }

    /// The bubble around `box`, with its tail down to the origin.
    private static func outline(_ shape: BubbleTheme.Shape, box: CGRect, tailRight: Bool) -> CGPath {
        let dir: CGFloat = tailRight ? -1 : 1
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
        }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
            CGPath(rect: CGRect(x: x, y: y, width: w, height: h), transform: nil)
        }
        func withDots(_ body: CGPath) -> CGPath {
            let all = CGMutablePath()
            for part in [body, circle(dir * 1.5, lift - 3.2, 3.2), circle(0, 1.3, 1.8)] { all.addPath(part) }
            return all
        }
        switch shape {
        case .puffy:
            return withDots(rounded(box, corner(box)))
        case .cloud:
            // A row of puffs along each side, just touching it.
            let inner = box.insetBy(dx: 7, dy: 7)
            var puffs: [CGPath] = []
            func row(from a: CGPoint, to b: CGPoint) {
                let length = hypot(b.x - a.x, b.y - a.y), n = max(1, (length / 12).rounded()), r = length / n * 0.62
                for i in 0...Int(n) {
                    let t = CGFloat(i) / n
                    puffs.append(circle(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, min(r, 7)))
                }
            }
            row(from: CGPoint(x: inner.minX, y: inner.minY), to: CGPoint(x: inner.maxX, y: inner.minY))
            row(from: CGPoint(x: inner.minX, y: inner.maxY), to: CGPoint(x: inner.maxX, y: inner.maxY))
            row(from: CGPoint(x: inner.minX, y: inner.minY), to: CGPoint(x: inner.minX, y: inner.maxY))
            row(from: CGPoint(x: inner.maxX, y: inner.minY), to: CGPoint(x: inner.maxX, y: inner.maxY))
            return withDots(puffs.reduce(CGPath(rect: inner, transform: nil)) { $0.union($1) })
        case .comic:
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: dir * -1, y: lift + 3))
            tail.addQuadCurve(to: .zero, control: CGPoint(x: dir * 1.5, y: lift * 0.5))
            tail.addQuadCurve(to: CGPoint(x: dir * 9, y: lift + 3), control: CGPoint(x: dir * 7, y: lift * 0.6))
            tail.closeSubpath()
            return rounded(box, min(9, box.height / 2)).union(tail)
        case .pixel:
            let b = block
            func tail(_ row: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGPath {
                rect(min(dir * from, dir * to) * b, row * b, (to - from) * b, b * 1.5)
            }
            return [rect(box.minX + b, box.minY + b, box.width - b * 2, box.height - b * 2),
                    rect(box.minX, box.minY + b * 2, box.width, box.height - b * 4),
                    tail(2, 0, 4), tail(1, 0, 3), tail(0, 0, 1.5)]
                .reduce(rect(box.minX + b * 2, box.minY, box.width - b * 4, box.height)) { $0.union($1) }
        }
    }

    /// A tiny empty bubble in the theme's colors, for the menu.
    static func swatch(_ theme: BubbleTheme) -> NSImage {
        NSImage(size: NSSize(width: 24, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: 0.62, y: 0.62)
            c.translateBy(x: 17, y: 1.5)
            let path = outline(theme.shape, box: CGRect(x: -side, y: lift, width: 33, height: 16), tailRight: false)
            c.setLineJoin(theme.shape == .pixel ? .miter : .round)
            for (color, width) in [(NSColor(white: 0.45, alpha: 0.6), 4.5), (NSColor(theme.border), 2.4)] {
                c.addPath(path)
                c.setStrokeColor(color.cgColor)
                c.setLineWidth(width)
                c.strokePath()
            }
            c.addPath(path)
            c.setFillColor(NSColor(theme.fill).cgColor)
            c.fillPath()
            return true
        }
    }

    // MARK: - Fonts

    private static var fonts: [BubbleFont: NSFont] = [:]

    /// The font at its bubble size times `scale`, registered for this app only. The rounded system font if its file
    /// isn't there.
    static func font(_ font: BubbleFont, scale: CGFloat = 1) -> NSFont {
        let base = fonts[font] ?? load(font)
        fonts[font] = base
        return scale == 1 ? base : NSFont(descriptor: base.fontDescriptor, size: base.pointSize * scale) ?? base
    }

    private static func load(_ font: BubbleFont) -> NSFont {
        let size = CGFloat(font.size)
        if let file = Resources.url("Fonts/\(font.file)") { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
        if let f = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: font.family]), size: size), f.familyName == font.family {
            guard let weight = font.weight else { return f }
            let dial = [0x77676874: weight]   // 'wght'
            return NSFont(descriptor: f.fontDescriptor.addingAttributes([.variation: dial]), size: size) ?? f
        }
        let system = NSFont.systemFont(ofSize: 11, weight: .semibold)
        return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 11) } ?? system
    }
}

private extension NSColor {
    /// 0xRRGGBB.
    convenience init(_ rgb: UInt32) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#endif
