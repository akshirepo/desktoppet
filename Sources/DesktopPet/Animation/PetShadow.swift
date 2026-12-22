#if canImport(AppKit)
import AppKit
import SpriteKit

/// A soft patch of shade on the floor under the pet. It follows the feet of whatever picture is showing, a moment
/// behind, so it doesn't jump when the pose changes, and shrinks and fades the higher the pet is.
final class PetShadow {
    let node: SKSpriteNode = {
        // A blurred dark oval, drawn once.
        let w = 96, h = 24
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        ctx.scaleBy(x: CGFloat(w) / CGFloat(h), y: 1)
        let colors = [NSColor(white: 0, alpha: 0.5).cgColor, NSColor(white: 0, alpha: 0.28).cgColor, NSColor(white: 0, alpha: 0).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 0.55, 1])!
        ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: CGFloat(h) / 2, options: [])
        let node = SKSpriteNode(texture: SKTexture(cgImage: ctx.makeImage()!))
        node.zPosition = -1
        node.isHidden = true
        return node
    }()

    /// What it covers on the floor, left and right of the feet.
    private var left: CGFloat = 0, right: CGFloat = 0
    /// How far below the feet the floor is. Nil when there's none to cast on.
    var drop: CGFloat?

    /// `feet` is what the picture showing covers near the floor, as it's facing. Nil keeps the last.
    func follow(_ feet: ClosedRange<CGFloat>?, dt: TimeInterval) {
        if let feet {
            let k = left == right ? 1 : min(1, CGFloat(dt) * 10)
            left += (feet.lowerBound - left) * k
            right += (feet.upperBound - right) * k
        }
        guard let drop, right > left else {
            node.isHidden = true
            return
        }
        let near = max(0.3, 1 - drop / 420)
        node.isHidden = false
        node.size = CGSize(width: (right - left) * 0.78 * near, height: 9 * near)
        node.alpha = 0.55 * near
        node.position = CGPoint(x: (left + right) / 2, y: -drop - 1)
    }
}
#endif
