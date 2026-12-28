#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum AnimState: String, CaseIterable, Codable {
    case idle, walk, run, sit, sleep, eat, beg, fall, land, wiggle, bath, fetch
    case wave, back, read, readSleep, music, watch, yawn, scared, happy, holdBall, kick, roam
    case clingSit, clingHang, clingPeek, clingLeft, clingRight, letGo, drink, thirsty, refreshed
    /// The same eating and drinking loops with the bowl half empty and empty.
    case eatHalf, eatEmpty, drinkHalf, drinkEmpty
    /// Hiding behind a display's left or right edge and peeking back in: on the floor (head and front paws round
    /// the edge) and hanging on to the edge higher up. See `EdgePeek` for the art convention.
    case peekEdge, holdEdge
    /// Being petted on its feet, for a pet whose `happy` is a sitting one.
    case happyStanding
    /// Its tricks: each plays once, from and back to the pose it starts in.
    case trickPaw, trickSpin, trickRoll, trickFlip
    /// With the other pet: facing it, touching noses, passing it the ball, and watching the TV it has put up.
    case ready, nuzzle, pass, watchAlong

    /// The pose a variant belongs to (eatHalf -> eat); itself for everything else.
    public var base: AnimState {
        switch self {
        case .eatHalf, .eatEmpty: return .eat
        case .drinkHalf, .drinkEmpty: return .drink
        case .happyStanding: return .happy
        default: return self
        }
    }
}

public struct AnimationSpec: Codable, Equatable {
    public var folder: String
    public var fps: Double
    public var loop: Bool
    public var anchor: [Double]
    /// Overrides the shared posture for this pet, e.g. a sheep that eats standing up.
    public var posture: Posture?
    /// Plays the folder's frames last to first, e.g. sit-to-stand from the stand-to-sit frames.
    public var reversed: Bool?
    /// Size correction for a pose drawn at a different scale than the rest of the pack (0.8 = draw 20% smaller).
    public var scale: Double?
    /// The box the art stays inside across the folder's frames, in canvas pixels from the top-left: [x, y, w, h].
    /// Only that part is kept in memory; the pose is still placed and measured by its full canvas.
    public var crop: [Double]?
    /// A transition drawn with its own timing plays exactly as drawn. Without this it's eased in and out.
    public var timed: Bool?
    /// Seen from the front or the back, it looks the same facing either way, so it needs no turning round.
    public var front: Bool?
    /// Drawn with something beside it, like its water bowl, that can't change sides: it turns round after.
    public var keepsSide: Bool?
    /// What it does besides repeating the loop (see `Life`).
    public var life: LifeSpec?
    /// What floats up from it: notes from its headphones, or just where its Zzz come from.
    public var puffs: PuffSpec?
    /// The TV it's watching.
    public var screen: ScreenSpec?
    /// Where it touches the other pet's nose, or the ball it passes, on its canvas in pixels from the top-left, and in
    /// which frames: [first, last], counted from 1.
    public var meet: [Double]?
    public var touch: [Int]?

    /// How long after it starts it gets there.
    public var touchesAfter: TimeInterval { touch?.first.map { Double(max(1, $0) - 1) / max(fps, 1) } ?? 0 }

    public init(folder: String, fps: Double, loop: Bool, anchor: [Double], posture: Posture? = nil, reversed: Bool? = nil) {
        self.folder = folder
        self.fps = fps
        self.loop = loop
        self.anchor = anchor
        self.posture = posture
        self.reversed = reversed
    }

    /// An act of this pose as art of its own: same place and size, its own frames.
    public func act(_ act: ActSpec) -> AnimationSpec {
        var spec = AnimationSpec(folder: act.folder, fps: act.fps, loop: false, anchor: anchor)
        spec.scale = scale
        spec.crop = act.crop
        spec.front = front
        spec.keepsSide = keepsSide
        return spec
    }
}

/// The ball it plays with, as drawn in its poses.
public struct BallSpec: Codable, Equatable {
    public var picture: String
    /// Where the catch puts it, on the canvas of `idle` in pixels from the top-left, and how long after the catch
    /// starts the drawn ball is there. Without these the drawn ball takes over at once.
    public var held: [Double]?
    public var after: Double?
}

public enum AnimationManifestError: Error, Equatable {
    case missingIdle
}

public struct AnimationManifest: Codable, Equatable {
    public var scale: Double?
    public var ball: BallSpec?
    public var states: [String: AnimationSpec]

    public static func load(from url: URL) throws -> AnimationManifest {
        let m = try JSONDecoder().decode(AnimationManifest.self, from: Data(contentsOf: url))
        guard m.states[AnimState.idle.rawValue] != nil else { throw AnimationManifestError.missingIdle }
        return m
    }

    public func resolve(_ state: AnimState) -> (state: AnimState, spec: AnimationSpec)? {
        if let spec = states[state.rawValue] { return (state, spec) }
        if state.base != state { return resolve(state.base) }
        // Packs without the hydration art borrow the closest older pose.
        let stand: [AnimState: AnimState] = [.drink: .eat, .thirsty: .beg, .refreshed: .happy]
        if let alt = stand[state], let spec = states[alt.rawValue] { return (alt, spec) }
        if let idle = states[AnimState.idle.rawValue] { return (.idle, idle) }
        return nil
    }

    /// One-shot transition animations by name (see `Bridge`), e.g. "stand>sit" or "enter:watch".
    public var bridges: [String: AnimationSpec]?
    /// Turning round, by the pose it starts from: from its first frame to a front view. The second half is the same
    /// frames mirrored, last to first.
    public var turns: [String: AnimationSpec]?
    /// Activities drawn from the same view (e.g. a side-on walk, run and kick) that switch into each other directly.
    public var directGroups: [[String]]?

    /// Every ordered pair inside a direct group.
    public var directPairs: Set<[AnimState]> {
        var pairs: Set<[AnimState]> = []
        for group in directGroups ?? [] {
            let states = group.compactMap(AnimState.init(rawValue:))
            for a in states { for b in states where a != b { pairs.insert([a, b]) } }
        }
        return pairs
    }

    /// States this pack has art for.
    public var available: Set<AnimState> { Set(states.keys.compactMap(AnimState.init(rawValue:))) }

    /// Shared postures with this pack's overrides applied.
    public var postures: [AnimState: Posture] {
        var p = Posture.defaults
        for (key, spec) in states {
            if let state = AnimState(rawValue: key), let override = spec.posture { p[state] = override }
        }
        for s in AnimState.allCases where s.base != s { p[s] = p[s.base] }
        p[.happyStanding] = states[AnimState.happyStanding.rawValue] == nil ? nil : .stand
        return p
    }

    public var missingStates: [AnimState] {
        AnimState.allCases.filter { states[$0.rawValue] == nil }
    }
}

public func animState(for behavior: Behavior, mode: BodyMode, isMoving: Bool,
                      isRunning: Bool = false, carrying: Bool = false) -> AnimState {
    switch mode {
    case .held: return .scared
    case .airborne: return .fall
    case .roaming: return carrying ? .holdBall : .roam
    case .clinging: return .clingSit   // callers with the spot use ClingSpot.animState
    case .peeking: return .peekEdge    // callers with the session use EdgePeekSession.animState
    case .entering: return .run
    case .grounded: break
    }
    if isMoving {
        switch behavior {
        case .zoomies, .chaseCursor, .fetch, .greet: return .run
        default: return isRunning ? .run : .walk
        }
    }
    switch behavior {
    case .sit: return .sit
    case .sleep, .idleSleep: return .sleep
    case .beg: return .beg
    case .eat: return .eat
    case .drink: return .drink
    case .bath: return .bath
    case .fetch: return .fetch
    case .greet, .wave: return .wave
    case .fall: return .fall
    case .turnAround: return .back
    case .read: return .read
    case .readSleep: return .readSleep
    case .music: return .music
    case .watchTV: return .watch
    case .yawn: return .yawn
    case .playBall: return .kick
    default: return .idle
    }
}
