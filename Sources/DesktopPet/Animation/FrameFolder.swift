#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// One folder of frames. The textures are decoded when the folder is first played and dropped again when
/// `FrameBudget` needs the room, so only what's been playing lately is in memory.
final class FrameFolder {
    let name: String
    let urls: [URL]
    /// Pixel size of the frames as drawn (the full canvas).
    let canvas: CGSize
    /// The part of the canvas that's kept (see `FrameLayout`).
    let crop: CGRect
    /// One texture per different picture. Nil while the folder isn't in memory.
    private(set) var textures: [SKTexture]?
    /// Which picture each frame shows.
    private(set) var pictures: [Int] = []
    /// How wide each picture is near the floor, in canvas pixels from the left: what its shadow covers.
    private(set) var footing: [ClosedRange<CGFloat>?] = []
    private(set) var bytes = 0

    init?(pack: URL, spec: AnimationSpec) {
        let dir = pack.appendingPathComponent(spec.folder).resolvingSymlinksInPath()
        urls = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard let first = urls.first, let source = CGImageSourceCreateWithURL(first as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return nil }
        name = spec.folder
        canvas = CGSize(width: w, height: h)
        crop = FrameLayout(canvas: canvas, crop: spec.crop, anchor: .zero).crop
    }

    struct Decoded: @unchecked Sendable {
        var images: [CGImage] = []
        var footing: [ClosedRange<CGFloat>?] = []
        var pictures: [Int] = []
    }

    /// Reads and cuts down every frame. Safe off the main thread. Frames with identical files share one picture
    /// (a held pose is stored as repeats).
    func decode() -> Decoded {
        var unique: [Data] = [], seen: [Data: Int] = [:], index: [Int] = []
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let i = seen[data] {
                index.append(i)
            } else {
                seen[data] = unique.count
                index.append(unique.count)
                unique.append(data)
            }
        }
        var decoded = [Cut?](repeating: nil, count: unique.count)
        let crop = self.crop, canvas = self.canvas
        decoded.withUnsafeMutableBufferPointer { out in
            let out = UncheckedSendableBox(out)
            DispatchQueue.concurrentPerform(iterations: unique.count) { i in
                out.value[i] = Self.cut(unique[i], crop: crop, canvas: canvas)
            }
        }
        // A frame that won't decode is skipped, like a missing file was.
        var result = Decoded(), slot: [Int: Int] = [:]
        for (i, cut) in decoded.enumerated() {
            guard let cut else { continue }
            slot[i] = result.images.count
            result.images.append(cut.image)
            result.footing.append(cut.footing)
        }
        result.pictures = index.compactMap { slot[$0] }
        return result
    }

    private typealias Cut = (image: CGImage, footing: ClosedRange<CGFloat>?)

    /// The frame's crop box as its own bitmap, so the rest of the canvas isn't kept.
    private static func cut(_ data: Data, crop: CGRect, canvas: CGSize) -> Cut? {
        let w = Int(crop.width), h = Int(crop.height)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        // The crop is measured from the top-left; Core Graphics draws from the bottom-left.
        ctx.draw(image, in: CGRect(x: -crop.minX, y: -(canvas.height - crop.maxY), width: canvas.width, height: canvas.height))
        guard let made = ctx.makeImage() else { return nil }
        // The lowest quarter of the canvas, from the top row down in memory.
        var left = w, right = -1
        if let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) {
            for y in min(max(0, Int(canvas.height * 0.7 - crop.minY)), h)..<h {
                let row = bytes + y * ctx.bytesPerRow
                if let x = (0..<w).first(where: { row[$0 * 4 + 3] > 0 }), x < left { left = x }
                if let x = (0..<w).last(where: { row[$0 * 4 + 3] > 0 }), x > right { right = x }
            }
        }
        return (made, left <= right ? crop.minX + CGFloat(left)...crop.minX + CGFloat(right + 1) : nil)
    }

    @discardableResult
    func install(_ decoded: Decoded) -> [SKTexture] {
        let made = decoded.images.map { SKTexture(cgImage: $0) }
        textures = made
        pictures = decoded.pictures
        footing = decoded.footing
        bytes = made.count * Int(crop.width) * Int(crop.height) * 4
        return made
    }

    func drop() { textures = nil }
}

private struct UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// Some art ready to be put on the sprite: its frames, and how and where they're drawn.
final class Clip {
    let spec: AnimationSpec
    let folder: FrameFolder
    let layout: FrameLayout
    /// Size of the sprite with this art, in the pet's own points.
    let size: CGSize
    let scale: CGFloat

    init(spec: AnimationSpec, folder: FrameFolder, packScale: CGFloat) {
        self.spec = spec
        self.folder = folder
        let anchor = spec.anchor.count == 2 ? CGPoint(x: spec.anchor[0], y: spec.anchor[1]) : CGPoint(x: 0.5, y: 0.5)
        layout = FrameLayout(canvas: folder.canvas, crop: spec.crop, anchor: anchor)
        scale = packScale * CGFloat(spec.scale ?? 1)
        size = CGSize(width: layout.crop.width * scale, height: layout.crop.height * scale)
        self.anchor = anchor
    }

    private let anchor: CGPoint

    /// Frames per second, always usable.
    var fps: Double { spec.fps.isFinite ? max(spec.fps, 1) : 1 }

    /// The frames in playing order. Empty until the folder has been decoded once.
    var reel: Reel {
        Reel(pictures: spec.reversed == true ? folder.pictures.reversed() : folder.pictures, frameTime: 1 / fps)
    }

    /// The whole canvas around the feet, whatever part of it is kept in memory.
    var canvasBounds: CGRect { FrameLayout.canvasBounds(canvas: folder.canvas, anchor: anchor, scale: scale) }

    /// The box the art stays in, around the feet, facing right.
    var box: CGRect {
        CGRect(x: -layout.anchor.x * size.width, y: -layout.anchor.y * size.height, width: size.width, height: size.height)
    }

    /// A place on the canvas (pixels from its top-left), relative to the feet, facing right.
    func point(_ place: [Double]) -> CGPoint? {
        guard place.count == 2 else { return nil }
        return CGPoint(x: (place[0] - anchor.x * folder.canvas.width) * scale,
                       y: ((1 - anchor.y) * folder.canvas.height - place[1]) * scale)
    }

    /// What a picture's shadow covers, around the feet, facing right.
    func footing(of picture: Int) -> ClosedRange<CGFloat>? {
        guard folder.footing.indices.contains(picture), let f = folder.footing[picture] else { return nil }
        let x0 = anchor.x * folder.canvas.width
        return (f.lowerBound - x0) * scale...(f.upperBound - x0) * scale
    }
}
#endif
