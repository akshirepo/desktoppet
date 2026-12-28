#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// The screen of its TV, laid over the one that's drawn. It shows the GIFs in a folder of yours, cut to the shape of the
/// screen, and otherwise nothing, so you see what's drawn. `Television` decides what's on.
final class TVScreen {
    let node = SKSpriteNode()
    /// Where it is around the feet, facing right.
    let frame: CGRect

    private let shape: ScreenShape
    private let folder: URL?
    private let television = Television()
    private let loader = DispatchQueue(label: "local.desktoppet.tv", qos: .utility)

    /// Pictures in the shape of the screen, and the same ones for a pet that faces left: that turns its whole picture
    /// round, so they're drawn backwards and come out right.
    private struct Reel {
        var ends: [TimeInterval] = []
        var ahead: [SKTexture] = [], back: [SKTexture] = []
    }
    private var reels: [String: Reel] = [:]
    private var snow = Reel()
    /// The files that are loaded, and when each was last changed.
    private var loaded: [URL: Date] = [:]

    init?(_ spec: ScreenSpec, in clip: Clip, shows folder: URL?) {
        guard let shape = ScreenShape(spec),
              let low = clip.point([shape.box.minX, shape.box.maxY]), let high = clip.point([shape.box.maxX, shape.box.minY])
        else { return nil }
        self.shape = shape
        self.folder = folder
        frame = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
        node.position = CGPoint(x: frame.midX, y: frame.midY)
        node.size = frame.size
        node.zPosition = 0.1
        node.isHidden = true
        load()
    }

    func zap() { television.zap() }

    /// Moves on what's on. True when a show has just started.
    func advance(_ dt: TimeInterval, on: Bool, mirrored: Bool) -> Bool {
        television.advance(dt)
        if on != television.isOn {
            if on { load() }                 // whatever you've put in the folder since
            television.turn(on: on)
        }
        var texture: SKTexture?
        var starts = false
        switch television.picture {
        case .show(let name, let at)?:
            starts = at == 0
            guard let reel = reels[name] else { break }
            let i = min(reel.ends.firstIndex { $0 > at } ?? .max, reel.ends.count - 1)
            texture = mirrored ? reel.back[i] : reel.ahead[i]
        case .snow?:
            texture = snow.ahead.randomElement()
        case nil:
            break
        }
        if node.isHidden != (texture == nil) { node.isHidden = texture == nil }
        if let texture, node.texture !== texture { node.texture = texture }
        return starts
    }

    // MARK: Loading

    /// About a minute of pictures over all shows is kept, which is some 30 MB on the sheep's screen.
    private static let mostFrames = 1500
    /// How long a picture that doesn't move stays on.
    private static let still: TimeInterval = 4

    private struct Frames: @unchecked Sendable {
        var ends: [TimeInterval] = []
        var ahead: [CGImage] = [], back: [CGImage] = []
    }

    private func load() {
        let had = loaded, shape = self.shape, folder = self.folder, needsSnow = snow.ahead.isEmpty
        loader.async { [weak self] in
            let snow = needsSnow ? Self.snow(shape) : nil
            var files: [URL: Date] = [:]
            let found = folder.flatMap {
                try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey],
                                                             options: .skipsHiddenFiles)
            } ?? []
            for url in found where ["gif", "png"].contains(url.pathExtension.lowercased()) {
                files[url] = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            }
            var shows: [String: Frames]?
            if files != had {
                var room = Self.mostFrames, read: [String: Frames] = [:]
                for url in files.keys.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where room > 0 {
                    let frames = Self.read(url, shape, most: room)
                    room -= frames.ends.count
                    if !frames.ends.isEmpty { read[url.lastPathComponent] = frames }
                }
                shows = read
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let snow { self.snow = Self.reel(snow) }
                guard let shows else { return }
                self.loaded = files
                self.reels = shows.mapValues(Self.reel)
                self.television.shows = self.reels.mapValues { $0.ends.last ?? 0 }
            }
        }
    }

    private static func reel(_ frames: Frames) -> Reel {
        func textures(_ images: [CGImage]) -> [SKTexture] {
            images.map {
                let t = SKTexture(cgImage: $0)
                t.filteringMode = .nearest
                return t
            }
        }
        return Reel(ends: frames.ends, ahead: textures(frames.ahead), back: textures(frames.back))
    }

    private static func read(_ url: URL, _ shape: ScreenShape, most: Int) -> Frames {
        var out = Frames()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return out }
        let count = CGImageSourceGetCount(source)
        var end: TimeInterval = 0
        for i in 0..<min(count, most) {
            guard let image = CGImageSourceCreateImageAtIndex(source, i, nil), let ahead = cut(image, shape, backwards: false),
                  let back = cut(image, shape, backwards: true) else { continue }
            end += count == 1 ? still : delay(source, i)
            out.ends.append(end)
            out.ahead.append(ahead)
            out.back.append(back)
        }
        return out
    }

    private static func delay(_ source: CGImageSource, _ i: Int) -> TimeInterval {
        let all = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
        let gif = all?[kCGImagePropertyGIFDictionary] as? [CFString: Any], png = all?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        let seconds = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double ?? 0
        // Browsers play a GIF that says next to nothing at ten a second, so that's what people see them made for.
        return seconds > 0.011 ? min(seconds, 60) : 0.1
    }

    /// The whole picture on the screen, with black beside or above it if it's another shape.
    private static func cut(_ image: CGImage, _ shape: ScreenShape, backwards: Bool) -> CGImage? {
        draw(shape) { ctx, size in
            let fit = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
            let w = CGFloat(image.width) * fit, h = CGFloat(image.height) * fit
            ctx.interpolationQuality = fit < 1 ? .high : .none
            if backwards {
                ctx.translateBy(x: size.width, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.draw(image, in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }

    private static func snow(_ shape: ScreenShape) -> Frames {
        var out = Frames()
        for _ in 0..<5 {
            guard let image = draw(shape, { ctx, size in
                for y in 0..<Int(size.height) {
                    for x in 0..<Int(size.width) {
                        ctx.setFillColor(gray: [0.12, 0.3, 0.55, 0.9].randomElement()!, alpha: 1)
                        ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                    }
                }
            }) else { continue }
            out.ahead.append(image)
        }
        return out
    }

    /// One dot of the screen to a pixel, on black, without the ones behind the frame.
    private static func draw(_ shape: ScreenShape, _ paint: (CGContext, CGSize) -> Void) -> CGImage? {
        let size = CGSize(width: shape.columns, height: shape.rows)
        guard let ctx = CGContext(data: nil, width: shape.columns, height: shape.rows, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.saveGState()
        paint(ctx, size)
        ctx.restoreGState()
        guard let bytes = ctx.data?.assumingMemoryBound(to: UInt32.self) else { return nil }
        let row = ctx.bytesPerRow / 4
        for y in 0..<shape.rows {
            for x in 0..<shape.columns where !shape.shows(column: x, row: y) { bytes[y * row + x] = 0 }
        }
        return ctx.makeImage()
    }
}
#endif
