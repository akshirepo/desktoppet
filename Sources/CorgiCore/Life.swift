import Foundation

/// Which way something is from the pet, in its own frame: `right` is where a pet drawn facing right looks.
public enum Toward: String, Codable {
    case left, right, up
}

/// How a pose is kept alive instead of repeating one loop: the loop is a breath, with a short stillness after it, and
/// now and then an act (a blink, an ear flick, a look to the side) that starts and ends on the loop's first picture.
public struct LifeSpec: Codable, Equatable {
    /// How long it stays still on the first picture between rounds, in seconds: [least, most]. None for a pose with a
    /// beat to keep, like nodding to music.
    public var rest: [Double]?
    /// How much slower or quicker a round can be: [0.9, 1.15].
    public var pace: [Double]?
    /// The poses held inside the loop itself vary in length too (reading, watching TV).
    public var loose: Bool?
    /// How much taller it gets breathing in: 0.03 for deep sleep, half that awake. It follows the breath in the frames,
    /// which at the size a pet has on screen is too small to see on its own.
    public var swell: Double?
    public var acts: [String: ActSpec]?

    public init(rest: [Double]? = nil, pace: [Double]? = nil, loose: Bool? = nil, swell: Double? = nil,
                acts: [String: ActSpec]? = nil) {
        self.rest = rest
        self.pace = pace
        self.loose = loose
        self.swell = swell
        self.acts = acts
    }

    /// How full its lungs are this far through a breath, 0 to 1: in over the first third, and slower out again.
    public static func lungs(at progress: Double) -> Double {
        let full = 0.36, empty = 0.92
        switch progress {
        case ...0, empty...: return 0
        case ..<full: return (1 - cos(.pi * progress / full)) / 2
        default: return (1 + cos(.pi * (progress - full) / (empty - full))) / 2
        }
    }

    /// A [least, most] pair from a manifest, if it's usable.
    static func range(_ pair: [Double]?) -> ClosedRange<Double>? {
        guard let pair, pair.count == 2, pair[0].isFinite, pair[1].isFinite, pair[0] <= pair[1] else { return nil }
        return pair[0]...pair[1]
    }
}

public struct ActSpec: Codable, Equatable {
    public var folder: String
    public var fps: Double
    /// About how many seconds pass between two of them: [least, most]. None for one it only does when there's reason to.
    public var every: [Double]?
    /// Set for a look: it also does this when you come by on that side.
    public var toward: Toward?
    /// For an act that lasts as long as its reason does, like `listen`: the frames it stays in meanwhile, [first, last],
    /// counted from 1. Before them it gets into it and after them out of it.
    public var hold: [Int]?
    public var crop: [Double]?

    public init(folder: String, fps: Double = 24, every: [Double]? = nil, toward: Toward? = nil, hold: [Int]? = nil,
                crop: [Double]? = nil) {
        self.folder = folder
        self.fps = fps
        self.every = every
        self.toward = toward
        self.hold = hold
        self.crop = crop
    }

    public enum Part: Equatable { case start, held, end }

    /// Which of its `count` frames a part is. Nil without a `hold` that fits.
    public func frames(of part: Part, count: Int) -> Range<Int>? {
        guard let hold, hold.count == 2, hold[0] > 1, hold[0] <= hold[1], hold[1] < count else { return nil }
        switch part {
        case .start: return 0..<hold[0] - 1
        case .held: return hold[0] - 1..<hold[1]
        case .end: return hold[1]..<count
        }
    }
}

/// Small pictures that float up from a pose at random moments, instead of being drawn into its loop.
public struct PuffSpec: Codable, Equatable {
    /// Places they start from, in canvas pixels from the top-left, for a pet drawn facing right.
    public var from: [[Double]]
    /// PNG files in the pack. None when the app brings the picture, like a sleeping pet's Zzz.
    public var pictures: [String]?
    /// Seconds between two of them: [least, most].
    public var every: [Double]?

    public init(from: [[Double]], pictures: [String]? = nil, every: [Double]? = nil) {
        self.from = from
        self.pictures = pictures
        self.every = every
    }

    /// The seconds to wait before the next one. Nil when this pose sends up nothing of its own.
    public func wait(using rng: inout some RandomNumberGenerator) -> TimeInterval? {
        guard pictures?.isEmpty == false, let range = LifeSpec.range(every) else { return nil }
        return .random(in: range, using: &rng)
    }
}

/// Decides what a pose does next, beat by beat. It's the timing that makes it look alive, so all of it is here and
/// none of it is in the art.
public final class Life {
    public enum Beat: Equatable {
        case round
        case rest(TimeInterval)
        case act(String)
        case listen(ActSpec.Part)
    }

    /// The act for while you're talking: it looks up with an ear pricked, and nods when you're done.
    public static let listen = "listen"

    /// An act this close is loaded, so it's ready by its turn.
    static let loadAhead: TimeInterval = 4
    /// After looking at you it doesn't look again for this long, whatever the mouse does.
    static let lookAgain: ClosedRange<Double> = 9...20

    public let spec: LifeSpec
    private var rng: any RandomNumberGenerator
    /// Seconds until each act wants to happen; below zero it's waiting for its turn.
    private var due: [String: TimeInterval] = [:]
    private var last: Beat = .rest(0)
    private var untilLook: TimeInterval = 0
    /// The look it's about to give you because you came by.
    public private(set) var noticed: String?
    /// You're saying something.
    public var isListening = false
    /// It's about to do something at a word, so it stays on the first picture until then.
    public var holdsStill = false

    public init(_ spec: LifeSpec, rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.spec = spec
        self.rng = rng
        settle()
    }

    /// A pose just taken up: the first acts come at any point of their usual gap, so it doesn't start with a wait.
    public func settle() {
        last = .rest(0)
        noticed = nil
        for (name, act) in (spec.acts ?? [:]).sorted(by: { $0.key < $1.key }) where act.hold == nil {
            let every = LifeSpec.range(act.every) ?? 10...20
            due[name] = random(every.lowerBound * 0.4...every.upperBound)
        }
    }

    public func advance(_ dt: TimeInterval) {
        for name in due.keys { due[name]! -= dt }
        untilLook -= dt
    }

    /// You came by on that side: the next still moment it looks, if this pose has a look that way.
    public func notice(_ toward: Toward) {
        guard untilLook <= 0, noticed == nil,
              let name = spec.acts?.filter({ $0.value.toward == toward }).keys.sorted().first else { return }
        due[name] = 0
        noticed = name
    }

    /// There's a reason for this act: it does it the next still moment.
    public func want(_ act: String) {
        if due[act] != nil { due[act] = 0 }
    }

    /// This pose has a way to listen.
    public var canListen: Bool { spec.acts?[Self.listen]?.hold != nil }

    /// It's about to look up from what it's doing, so it doesn't linger over that.
    public var isWanted: Bool {
        if case .listen = last { return false }
        return isListening && canListen
    }

    /// You're done, and it's still all ears.
    public var hasHeard: Bool { last == .listen(.held) && !isListening }

    /// The act to have loaded by now.
    public var upcoming: String? {
        isWanted ? Self.listen : noticed ?? due.filter { $0.value < Self.loadAhead }.min { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    /// What comes after the beat that just ended. An act that isn't loaded yet waits for the next chance.
    public func next(isReady: (String) -> Bool = { _ in true }) -> Beat {
        last = following(isReady)
        if case .act(let name) = last {
            due[name] = random(LifeSpec.range(spec.acts?[name]?.every) ?? 10...20)
            if spec.acts?[name]?.toward != nil { untilLook = random(Self.lookAgain) }
            if noticed == name { noticed = nil }
        }
        return last
    }

    private func following(_ isReady: (String) -> Bool) -> Beat {
        if holdsStill { return .rest(0.05) }
        if case .listen(let part) = last, part != .end { return .listen(isListening ? .held : .end) }
        if isWanted, isReady(Self.listen) { return .listen(.start) }
        let rest = LifeSpec.range(spec.rest).flatMap { $0.upperBound > 0 ? $0 : nil }
        switch last {
        case .round where rest != nil, .act where rest != nil, .listen where rest != nil:
            // A breath out is followed by nothing for a moment.
            if noticed.map(isReady) != true { return .rest(random(rest!)) }
        default:
            break
        }
        switch last {
        case .act, .listen: return .round
        case .round, .rest: break
        }
        if let name = noticed, isReady(name) { return .act(name) }
        // Of those waiting, the one that has waited longest.
        let ready = due.filter { $0.value <= 0 && isReady($0.key) }
        return ready.min { ($0.value, $0.key) < ($1.value, $1.key) }.map { .act($0.key) } ?? .round
    }

    /// One round of the loop, a little slower or quicker than the last.
    public func round(of reel: Reel) -> Reel {
        let paced = LifeSpec.range(spec.pace).map { reel.paced(random($0)) } ?? reel
        return spec.loose == true ? loosened(paced) : paced
    }

    /// An act with its held poses a little longer or shorter than last time. One that keeps a beat plays as drawn.
    public func act(_ reel: Reel) -> Reel {
        spec.rest == nil ? reel : loosened(reel)
    }

    private func loosened(_ reel: Reel) -> Reel { reel.loosened(holdsOf: 4) { random(0.7...1.6) } }

    private func random(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &rng) }
}
