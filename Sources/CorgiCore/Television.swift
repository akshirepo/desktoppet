#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Where the screen of its TV is in a pose's pictures, so that something else can be on.
public struct ScreenSpec: Codable, Equatable {
    /// Its corners in canvas pixels from the top-left: top left, top right, bottom right, bottom left. The sides are upright.
    public var corners: [[Double]]
    /// The frame of `enter:` this pose in which the picture comes on, counted from 1. Before it the TV isn't there yet.
    public var on: Int?

    public init(corners: [[Double]], on: Int? = nil) {
        self.corners = corners
        self.on = on
    }
}

/// The dots of that screen: a grid as coarse as the art, less the ones the slanted frame covers.
public struct ScreenShape: Equatable {
    /// Canvas pixels to a dot.
    public static let dot = 2.0
    /// All of it, in canvas pixels from the top-left.
    public let box: CGRect
    public let columns: Int
    public let rows: Int
    private let covered: [ClosedRange<Double>]

    public init?(_ spec: ScreenSpec) {
        let c = spec.corners
        guard c.count == 4, c.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isFinite) }) else { return nil }
        let left = c[0][0], right = c[1][0], top = min(c[0][1], c[1][1]), bottom = max(c[2][1], c[3][1])
        guard right - left >= Self.dot, bottom - top >= Self.dot, right - left < 2000, bottom - top < 2000 else { return nil }
        box = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        columns = Int((right - left) / Self.dot)
        rows = Int((bottom - top) / Self.dot)
        covered = (0..<columns).map { i in
            let t = (Double(i) + 0.5) * Self.dot / (right - left)
            func edge(_ from: Double, _ to: Double) -> Double { ((from + (to - from) * t - top) / Self.dot).rounded() }
            let first = edge(c[0][1], c[1][1])
            return first...max(first, edge(c[3][1], c[2][1]))
        }
    }

    /// Whether you can see that dot, counted from the top left.
    public func shows(column: Int, row: Int) -> Bool {
        covered.indices.contains(column) && covered[column].contains(Double(row) + 0.5)
    }
}

/// What's on TV. When it comes on there's one of your shows first and then what's always on, with another of yours now
/// and then. Zapping goes to the next one.
public final class Television {
    public enum Picture: Equatable {
        /// This far into one of your shows.
        case show(String, at: TimeInterval)
        /// Nothing but snow, between two channels.
        case snow
    }

    static let pause: ClosedRange<TimeInterval> = 60...140
    static let snowing: TimeInterval = 0.3

    /// Your shows, and how long each of them is.
    public var shows: [String: TimeInterval] = [:] {
        didSet { if let name = playing?.name, shows[name] == nil { playing = nil } }
    }
    public private(set) var isOn = false
    private var playing: (name: String, at: TimeInterval)?
    private var snow: TimeInterval = 0
    private var wait: TimeInterval = 0
    /// The ones to come, so each has its turn before any comes round again.
    private var line: [String] = []
    private var last: String?
    private var rng: any RandomNumberGenerator

    public init(rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) { self.rng = rng }

    /// Nil for what's always on.
    public var picture: Picture? {
        guard isOn else { return nil }
        return snow > 0 ? .snow : playing.map { .show($0.name, at: $0.at) }
    }

    public func turn(on: Bool) {
        guard on != isOn else { return }
        isOn = on
        playing = nil
        snow = 0
        wait = 0
        if on { startNext() }
    }

    /// Next channel. Without shows of yours that's a bit of snow and the same thing again.
    public func zap() {
        guard isOn else { return }
        playing = nil
        snow = Self.snowing
        wait = 0
    }

    public func advance(_ dt: TimeInterval) {
        guard isOn, dt > 0 else { return }
        if snow > 0 {
            snow -= dt
            if snow <= 0 { startNext() }
        } else if let now = playing {
            playing = (now.name, now.at + dt)
            if now.at + dt >= shows[now.name] ?? 0 {
                playing = nil
                wait = Double.random(in: Self.pause, using: &rng)
            }
        } else {
            wait -= dt
            if wait <= 0 { startNext() }
        }
    }

    private func startNext() {
        line.removeAll { shows[$0] == nil }
        if line.isEmpty {
            line = shows.keys.sorted().shuffled(using: &rng)
            if line.count > 1, line[0] == last { line.swapAt(0, line.count - 1) }
        }
        guard !line.isEmpty else { return }
        let name = line.removeFirst()
        last = name
        playing = (name, 0)
    }
}
