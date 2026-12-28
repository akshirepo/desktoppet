import Foundation

/// One playing of some art: which picture shows, and for how long, frame by frame.
public struct Reel: Equatable {
    public private(set) var pictures: [Int]
    public private(set) var times: [TimeInterval]

    public var duration: TimeInterval { times.reduce(0, +) }

    /// Times that aren't usable count as a hair's breadth, so a reel always gets to its end.
    public init(pictures: [Int], times: [TimeInterval]) {
        self.pictures = pictures
        self.times = zip(pictures, times).map { $1.isFinite ? max($1, 0.001) : 0.001 }
    }

    public init(pictures: [Int], frameTime: TimeInterval) {
        self.init(pictures: pictures, times: Array(repeating: frameTime, count: pictures.count))
    }

    /// Standing still on one picture.
    public static func hold(_ picture: Int, for seconds: TimeInterval) -> Reel {
        Reel(pictures: [picture], times: [seconds])
    }

    /// Some of its frames, or all of it when they aren't there.
    public func part(_ frames: Range<Int>) -> Reel {
        guard frames.lowerBound >= 0, frames.upperBound <= pictures.count, !frames.isEmpty else { return self }
        return Reel(pictures: Array(pictures[frames]), times: Array(times[frames]))
    }

    /// The whole of it slower (above 1) or quicker.
    public func paced(_ factor: Double) -> Reel {
        Reel(pictures: pictures, times: times.map { $0 * factor })
    }

    /// Every pose that's held for `frames` or more lasts `factor()` times as long, a new factor for each one. The
    /// movement between them plays as drawn, so a look to the side takes as long as it takes but never the same time twice.
    public func loosened(holdsOf frames: Int, _ factor: () -> Double) -> Reel {
        var times = self.times, i = 0
        while i < pictures.count {
            let end = pictures[i...].firstIndex { $0 != pictures[i] } ?? pictures.count
            if end - i >= frames {
                let k = factor()
                for j in i..<end { times[j] *= k }
            }
            i = end
        }
        return Reel(pictures: pictures, times: times)
    }

    /// A move that eases in and out: the first and last frames linger, the middle goes faster, the total stays the
    /// same. For art drawn at one even speed.
    public func eased() -> Reel {
        let n = Double(pictures.count)
        guard n > 2 else { return self }
        let weights = pictures.indices.map { 1 + 0.6 * cos(2 * .pi * (Double($0) + 0.5) / n) }
        let total = weights.reduce(0, +), length = duration
        return Reel(pictures: pictures, times: weights.map { $0 / total * length })
    }
}

/// Runs reels against the controller's clock: loops, which ask for the next reel when one ends, and one-shots, which
/// say when they're done. `Art` is whatever the caller needs to know which pictures are meant.
public final class FramePlayer<Art> {
    public struct Take {
        public let art: Art
        public let reel: Reel
        public init(_ art: Art, _ reel: Reel) {
            self.art = art
            self.reel = reel
        }
    }

    public private(set) var take: Take?
    public private(set) var frame = 0
    /// How fast it plays: a slow walk has slow legs.
    public var speed = 1.0
    /// Seconds spent in the current frame.
    private var into: TimeInterval = 0
    private var next: (() -> Take?)?
    private var done: (() -> Void)?
    /// Changes whenever something else is put on, so a callback that does that isn't overwritten afterwards.
    private var generation = 0

    public init() {}

    public var picture: Int? { take.flatMap { $0.reel.pictures.indices.contains(frame) ? $0.reel.pictures[frame] : nil } }
    public var isLooping: Bool { next != nil }
    /// How far through the current reel it is, 0 to 1.
    public var progress: Double { take.map { min(1, elapsed / max($0.reel.duration, 0.001)) } ?? 0 }
    private var elapsed: TimeInterval { (take?.reel.times[..<frame].reduce(0, +) ?? 0) + into }

    /// Plays `take`, then whatever `next` gives, for as long as it gives something.
    public func loop(_ take: Take, next: @escaping () -> Take?) {
        put(on: take)
        self.next = next
    }

    /// Lets the reel that's playing finish, then loops on with `next` instead.
    public func thenLoop(_ next: @escaping () -> Take?) { self.next = next }

    /// Plays `take` once, stays on its last picture and calls `done`. Putting something else on first cancels that.
    public func once(_ take: Take, done: (() -> Void)? = nil) {
        put(on: take)
        self.done = done
    }

    private func put(on take: Take) {
        generation += 1
        next = nil
        done = nil
        self.take = take
        frame = 0
        into = 0
    }

    /// Cuts the current reel short and goes on with the loop's next one.
    public func skip() {
        guard let take = next?() else { return }
        self.take = take
        frame = 0
        into = 0
    }

    public func advance(_ dt: TimeInterval) {
        guard dt.isFinite, dt > 0 else { return }
        var left = dt * max(speed, 0)
        while left > 0, let take, frame < take.reel.times.count {
            let rest = take.reel.times[frame] - into
            if left < rest {
                into += left
                return
            }
            left -= rest
            into = 0
            if frame + 1 < take.reel.times.count {
                frame += 1
            } else if let next {
                let mine = generation
                let following = next()
                guard generation == mine else { return }
                guard let following else {
                    self.next = nil
                    into = rest
                    return
                }
                self.take = following
                frame = 0
            } else {
                // Finished: it stays on the last picture.
                into = take.reel.times[frame]
                let done = self.done
                self.done = nil
                done?()
                return
            }
        }
    }

    /// Seconds until the loop can be left without a jump (see `LoopBreak`), at the speed it's going now.
    public func timeToBreak(parts: Int) -> TimeInterval? {
        guard isLooping, let reel = take?.reel else { return nil }
        return LoopBreak.wait(elapsed: elapsed, reel: reel, parts: parts).map { $0 / max(speed, 0.05) }
    }
}
