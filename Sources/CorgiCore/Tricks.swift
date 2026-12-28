#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Something you can teach it. Each has a sign you give with the mouse, and a level it has to reach first.
public enum Trick: String, CaseIterable {
    case paw, spin, roll, flip

    public var level: Int {
        switch self {
        case .paw: return 1
        case .spin: return 2
        case .roll: return 4
        case .flip: return 7
        }
    }

    public var name: String {
        switch self {
        case .paw: return "Give a Paw"
        case .spin: return "Spin"
        case .roll: return "Roll Over"
        case .flip: return "Backflip"
        }
    }

    /// As in "I can learn to …".
    public var verb: String {
        switch self {
        case .paw: return "give a paw"
        case .spin: return "spin"
        case .roll: return "roll over"
        case .flip: return "do a flip"
        }
    }

    public var sign: String {
        switch self {
        case .paw: return "Double-click it"
        case .spin: return "Circle around it"
        case .roll: return "Over its head and back"
        case .flip: return "From it up, twice, fast"
        }
    }

    public var state: AnimState {
        switch self {
        case .paw: return .trickPaw
        case .spin: return .trickSpin
        case .roll: return .trickRoll
        case .flip: return .trickFlip
        }
    }

    /// What it does when it has got it wrong: it sits there, stops halfway round, or does one it does know.
    public var muddle: AnimState {
        switch self {
        case .paw: return .sit
        case .spin: return .back
        case .roll: return .trickPaw
        case .flip: return .trickSpin
        }
    }

    /// Out of three, for having tried it that often.
    public static func stars(tries: Int) -> Int { tries >= mastered ? 3 : tries >= 6 ? 2 : tries >= 2 ? 1 : 0 }
    /// It never gets it wrong after this many tries.
    public static let mastered = 12
    static func chance(tries: Int) -> Double { min(1, 0.35 + 0.65 * Double(tries) / Double(mastered)) }
    /// It gets there: this many wrong in a row is the most.
    static let mostWrong = 2
}

/// Reads the signs you make around the pet with the cursor. Where the cursor is, seen from the pet, in the order it
/// got there: all the way round is one sign, over its head and back another.
public struct HandSigns {
    enum Zone { case left, right, above, below, middle }

    static let within: TimeInterval = 2.4, quick: TimeInterval = 1.3
    /// Not twice from one movement that goes on a little.
    static let again: TimeInterval = 1.5
    /// How far up counts as past its head, from its middle and for its height. Stroking it doesn't get there.
    private static let overhead: CGFloat = 0.75
    private static let signs: [([Zone], Trick)] = {
        let round: [Zone] = [.left, .above, .right, .below]
        let ways = [round, round.reversed()].flatMap { way in (0..<4).map { i in (0...4).map { way[(i + $0) % 4] } } }
        return ways.map { ($0, .spin) } + [([.left, .above, .right, .above, .left], .roll), ([.right, .above, .left, .above, .right], .roll)]
    }()
    private static let upTwice: [Zone] = [.middle, .above, .middle, .above]

    private typealias Path = [(zone: Zone, at: TimeInterval)]
    private var been: Path = []
    /// The same, with only what's well over its head counting as above it.
    private var jumped: Path = []
    private var last: CGPoint?
    private var quietUntil: TimeInterval = 0

    public init() {}

    /// The cursor is at `p` and the pet at `pet`. Call it all the time; the moment a sign is complete it returns it.
    public mutating func feel(_ p: CGPoint, pet: CGRect, at now: TimeInterval) -> Trick? {
        defer { last = p }
        // It's your hand that makes the sign: a pet that walks by under a resting cursor means nothing.
        guard now >= quietUntil, let last, last != p else { return nil }
        // A quick hand is seen in a few places only, but it has been everywhere in between.
        let steps = min(40, Int(hypot(p.x - last.x, p.y - last.y) / 12) + 1)
        for i in 1...steps {
            let k = CGFloat(i) / CGFloat(steps)
            let on = CGPoint(x: last.x + (p.x - last.x) * k, y: last.y + (p.y - last.y) * k)
            if let trick = pass(on, pet: pet, at: now) { return trick }
        }
        return nil
    }

    private mutating func pass(_ p: CGPoint, pet: CGRect, at now: TimeInterval) -> Trick? {
        guard pet.insetBy(dx: -pet.width * 1.3, dy: -pet.height * 1.1).contains(p) else {
            (been, jumped) = ([], [])
            return nil
        }
        guard let zone = Self.zone(of: p, around: pet) else { return nil }
        var trick: Trick?
        if Self.enter(zone, &been, at: now, within: Self.within) {
            trick = Self.signs.first { been.map(\.zone).suffix($0.0.count) == $0.0[...] }?.1
        }
        if zone != .above || p.y >= pet.midY + pet.height * Self.overhead, Self.enter(zone, &jumped, at: now, within: Self.quick),
           jumped.map(\.zone).suffix(4) == Self.upTwice[...] { trick = .flip }
        guard let trick else { return nil }
        (been, jumped) = ([], [])
        quietUntil = now + Self.again
        return trick
    }

    /// True when that's somewhere else than before.
    private static func enter(_ zone: Zone, _ path: inout Path, at now: TimeInterval, within: TimeInterval) -> Bool {
        guard zone != path.last?.zone else { return false }
        path.append((zone, now))
        path.removeAll { now - $0.at > within }
        return true
    }

    /// Nil in between, at the corners.
    static func zone(of p: CGPoint, around pet: CGRect) -> Zone? {
        let x = (p.x - pet.midX) / pet.width, y = (p.y - pet.midY) / pet.height
        if abs(x) < 0.3, abs(y) < 0.3 { return .middle }
        if abs(x) >= 0.45 { return y < 0.45 ? (x < 0 ? .left : .right) : nil }
        return y >= 0.42 ? .above : y <= -0.36 ? .below : nil
    }
}
