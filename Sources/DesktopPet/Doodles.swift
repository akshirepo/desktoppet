#if canImport(AppKit)
import AppKit
import SpriteKit

/// Hand-drawn doodle icons bundled under Contents/Resources/Doodles (see Assets/Doodles).
/// Every lookup returns nil when the resources are missing (e.g. `swift run`), so callers keep a text fallback.
enum Doodles {
    private static var images: [String: NSImage] = [:]
    private static var textures: [String: SKTexture] = [:]

    static func image(_ relativePath: String) -> NSImage? {
        if let cached = images[relativePath] { return cached }
        guard let url = Resources.url("Doodles/\(relativePath)"),
              let img = NSImage(contentsOf: url) else { return nil }
        images[relativePath] = img
        return img
    }

    /// Scene texture. The soft sticker-style icons (soft/, drawn by scripts/soft_icons.py) come first, so what floats
    /// around the pet matches its speech bubble; anything not redrawn falls back to the pixel doodles
    /// ("heart", "zzz", ... in effects/2x; "menu:feed" in the color menu icons). With `pixel` those come first.
    static func texture(_ name: String, pixel: Bool = false) -> SKTexture? {
        let key = pixel ? "pixel:" + name : name
        if let cached = textures[key] { return cached }
        let plain = name.hasPrefix("menu:") ? String(name.dropFirst(5)) : name
        let path = name.hasPrefix("menu:") ? "menu/color/48/\(plain).png" : "effects/2x/\(name).png"
        let soft = "soft/\(plain).png"
        guard let img = image(pixel ? path : soft) ?? image(pixel ? soft : path) else { return nil }
        let t = SKTexture(image: img)
        textures[key] = t
        return t
    }

    /// Black template icon for menus; macOS tints it for light/dark mode.
    static func menuIcon(_ name: String, size: CGFloat = 16) -> NSImage? {
        template(image("menu/black/48/\(name).png"), size: size)
    }

    /// Full-color icon, e.g. for the Stats popover.
    static func colorIcon(_ name: String, size: CGFloat) -> NSImage? {
        sized(image("menu/color/48/\(name).png"), size: size)
    }

    /// The pet's face, for the menu bar and the Character menu. Its eyes are closed while it sleeps.
    static func face(sheep: Bool, asleep: Bool = false, size: CGFloat = 18) -> NSImage? {
        template(image("status/" + (sheep ? "sheep" : "corgi") + (asleep ? "-asleep" : "") + ".svg"), size: size)
    }

    private static func sized(_ img: NSImage?, size: CGFloat) -> NSImage? {
        guard let copy = img?.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    private static func template(_ img: NSImage?, size: CGFloat) -> NSImage? {
        let copy = sized(img, size: size)
        copy?.isTemplate = true
        return copy
    }
}
#endif
