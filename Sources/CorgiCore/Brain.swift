import Foundation

public enum Behavior: String, CaseIterable {
    case idle, walk, sit, sleep, zoomies, chaseCursor, hopToWindow, beg
    case eat, drink, fetch, bath, dangle, fall, greet
    case goHome, read, readSleep, music, watchTV, wave, turnAround, playBall
    case yawn, idleSleep, chaseMe, ballChase
    /// Came to the cursor to ask for something it needs (food, a bath, play or a nap).
    case askCare
    case cling
    /// Hiding behind a display edge and peeking back in, after being dropped next to it (see `EdgePeekSession`).
    case peek
    /// Running in from the screen edge after a switch to another Space, to a spot set by the caller.
    case arrive
    /// Doing a trick you asked for.
    case trick
    /// Something the two of them do together. `Duo` says where to be and what to do there.
    case together

    /// Behaviors the brain picks on its own. The rest only happen through `interrupt`.
    public static let autonomous: [Behavior] = [
        .idle, .walk, .sit, .sleep, .zoomies, .chaseCursor, .hopToWindow,
        .goHome, .read, .music, .watchTV, .wave, .turnAround, .playBall, .ballChase,
    ]

    /// Behaviors during which energy refills at the asleep rate.
    public var countsAsSleep: Bool { self == .sleep || self == .readSleep || self == .idleSleep }

    /// Quiet things it does at home when nobody's around.
    public static let hobbies: Set<Behavior> = [.read, .music, .watchTV, .playBall]

    /// Over in a moment. A hobby it was in the middle of goes on afterwards.
    public static let interludes: Set<Behavior> = [.arrive, .beg, .greet, .askCare, .trick, .together]

    /// How hard the behavior works it, for the extra hunger, thirst and energy it costs.
    public var exertion: Exertion {
        switch self {
        case .zoomies, .chaseMe, .ballChase, .fetch, .chaseCursor: return .hard
        case .walk, .hopToWindow, .goHome, .playBall, .greet, .askCare, .arrive, .trick, .together: return .light
        default: return .rest
        }
    }
}

public struct BrainConfig {
    /// How long things last while you're paying it attention.
    public var durations: [Behavior: ClosedRange<Double>] = [
        .idle: 4...10, .walk: 3...8, .sit: 6...14, .sleep: 60...180,
        .zoomies: 4...8, .chaseCursor: 5...5, .hopToWindow: 6...8, .beg: 5...6,
        .goHome: 30...30, .read: 20...60, .readSleep: 30...90, .music: 20...60, .watchTV: 30...90,
        .wave: 2...2, .turnAround: 3...5, .playBall: 8...15, .ballChase: 30...30,
        .yawn: 2.5...3, .cling: 1800...2400,
    ]
    /// And while you're busy with something else: it settles down with a book for minutes at a time, so it isn't
    /// flickering in the corner of your eye. Anything not listed lasts as long as above.
    public var calmDurations: [Behavior: ClosedRange<Double>] = [
        .idle: 20...50, .sit: 60...150, .read: 180...480, .readSleep: 180...360, .music: 180...420,
        .watchTV: 240...600,
    ]
    public var wakeEnergy = 95.0
    /// On a low battery sleep doesn't help much: it only naps, with this much energy, and for a few minutes.
    public var napEnergy = 60.0
    public var naps: ClosedRange<Double> = 150...480
    /// Seconds of reading before the one-time doze roll, and the chance it dozes off.
    public var readDozeAfter = 15.0
    public var calmReadDozeAfter = 120.0
    public var readDozeChance = 0.3
    /// Within this long of your last pet, click or care action it stays close and lively.
    public var engagedFor: TimeInterval = 120
    /// Chance it keeps going with the same hobby instead of picking something new, while you're busy.
    public var hobbyStickiness = 0.4
    /// Back at a hobby after a short interruption, it stays with it at least this long.
    public var shortestReturn = 15.0
    /// Below this energy it yawns and goes to sleep instead of picking something else.
    public var bedtimeEnergy = 25.0

    /// How often it yawns before going on to something else when the battery is low.
    public var sleepyYawns = 0.3

    public init() {}
}

public struct BrainContext {
    public var needs: NeedsState
    public var lowThreshold: Double
    public var canHop: Bool
    public var atHome: Bool
    public var secondsAwayFromHome: TimeInterval
    public var bored: Bool
    public var secondsSinceInteraction: TimeInterval
    /// Just put down somewhere by the user: stay around there instead of heading home.
    public var stayPut: Bool
    /// You're in a call, a full screen app or a focus session: it keeps to something quiet where it is.
    public var hush: Bool
    /// You have music on.
    public var musicOn = false
    /// The focus timer is running: it reads along, and leaves the TV off.
    public var working = false
    /// The battery is low, and so is the pet: nothing that takes any effort, and rather a nap.
    public var sleepy = false

    public init(needs: NeedsState, lowThreshold: Double, canHop: Bool,
                atHome: Bool = false, secondsAwayFromHome: TimeInterval = 0, bored: Bool = false,
                secondsSinceInteraction: TimeInterval = 0, stayPut: Bool = false, hush: Bool = false) {
        self.secondsSinceInteraction = secondsSinceInteraction
        self.stayPut = stayPut
        self.hush = hush
        self.needs = needs
        self.lowThreshold = lowThreshold
        self.canHop = canHop
        self.atHome = atHome
        self.secondsAwayFromHome = secondsAwayFromHome
        self.bored = bored
    }
}

public final class Brain {
    public let config: BrainConfig
    private var rng: any RandomNumberGenerator
    public private(set) var current: Behavior = .idle
    public private(set) var remaining: TimeInterval = 0
    private var readElapsed: TimeInterval = 0
    private var readRolled = false
    /// The hobby it was in the middle of when something short came up, and how much of it was left.
    private var unfinished: (hobby: Behavior, left: TimeInterval)?
    /// True while it sits down to catch its breath after running around.
    public private(set) var catchingBreath = false
    private var hasJustSlept = false

    public init(config: BrainConfig = .init(), rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.config = config
        self.rng = rng
    }

    private func random(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + random() * (range.upperBound - range.lowerBound)
    }

    private func random() -> Double {
        Double(rng.next() >> 11) / Double(1 << 53)
    }

    /// You petted it or played with it a moment ago, so it's lively. Otherwise it keeps you quiet company.
    public func isEngaged(_ ctx: BrainContext) -> Bool {
        !ctx.hush && ctx.secondsSinceInteraction < config.engagedFor
    }

    /// Things it can do without moving about or making a show of it.
    private static let quiet: Set<Behavior> = [.idle, .sit, .sleep, .read, .music, .watchTV]

    public func weights(_ ctx: BrainContext) -> [Behavior: Double] {
        let n = ctx.needs
        let playful = n.happiness > 70 && n.energy > 60
        var w: [Behavior: Double]
        if isEngaged(ctx) {
            w = [.idle: 3, .walk: 3, .sit: 4, .chaseCursor: playful ? 2.5 : 1.5, .wave: 1.5, .turnAround: 0.7,
                 .zoomies: playful ? 1.5 : 0.3, .hopToWindow: playful ? 1.5 : 0.7,
                 .read: 0.3, .music: 0.3, .watchTV: 0.3, .playBall: 0.7]
        } else {
            w = [.idle: 1, .walk: ctx.atHome ? 0.8 : 1.5, .sit: 2, .chaseCursor: 0, .wave: 0.2, .turnAround: 0.3,
                 .zoomies: playful ? 0.3 : 0, .hopToWindow: playful ? 0.7 : 0.3,
                 .read: 3, .music: 3, .watchTV: 3, .playBall: 0.6,
                 .goHome: ctx.atHome || ctx.stayPut ? 0 : min(6, max(0, ctx.secondsAwayFromHome) / 60),
                 .ballChase: ctx.bored ? 0.5 : 0]
        }
        if n.happiness < ctx.lowThreshold {
            w[.zoomies] = 0
            w[.walk]! *= 0.5
            w[.sit]! += 2
        }
        if n.hunger < ctx.lowThreshold || n.thirst < ctx.lowThreshold { w[.zoomies] = 0 }
        // Only naps when it's actually getting tired.
        w[.sleep] = n.energy < 50 ? (50 - n.energy) / 5 : 0
        if n.energy < ctx.lowThreshold {
            w[.sleep]! += 10
            for b in [Behavior.zoomies, .chaseCursor, .hopToWindow, .music, .wave, .turnAround, .playBall, .ballChase] {
                w[b] = 0
            }
        }
        if ctx.musicOn { w[.music]! *= 3 }
        if ctx.working {
            w[.read]! *= 3
            w[.watchTV] = 0
        }
        if ctx.sleepy {
            for b in [Behavior.zoomies, .chaseCursor, .hopToWindow, .wave, .turnAround, .playBall, .ballChase] { w[b] = 0 }
            w[.walk]! *= 0.4
            if !hasJustSlept { w[.sleep]! += 5 }
        }
        if !ctx.canHop { w[.hopToWindow] = 0 }
        if ctx.hush { for b in w.keys where !Self.quiet.contains(b) { w[b] = 0 } }
        return w
    }

    public func choose(_ ctx: BrainContext) -> Behavior {
        let w = weights(ctx)
        let total = Behavior.autonomous.reduce(0) { $0 + (w[$1] ?? 0) }
        var roll = random() * total
        for b in Behavior.autonomous {
            roll -= w[b] ?? 0
            if roll < 0 { return b }
        }
        return .idle
    }

    @discardableResult
    public func update(dt: TimeInterval, _ ctx: BrainContext) -> Behavior? {
        remaining -= dt
        let engaged = isEngaged(ctx)
        // Settled in for minutes and now you're playing with it: it finishes the page and gets up.
        if engaged && config.calmDurations[current] != nil && !current.countsAsSleep {
            remaining = min(remaining, config.durations[current]?.upperBound ?? 10)
        }
        if current == .read {
            readElapsed += dt
            let dozeAfter = engaged ? config.readDozeAfter : config.calmReadDozeAfter
            if ctx.needs.energy < ctx.lowThreshold || (!readRolled && readElapsed >= dozeAfter) {
                let doze = ctx.needs.energy < ctx.lowThreshold || random() < config.readDozeChance
                readRolled = true
                if doze { return start(.readSleep, engaged: engaged) }
            }
        }
        guard remaining <= 0 else { return nil }
        // Too tired for it by now, it goes to bed instead.
        if Behavior.interludes.contains(current), let back = unfinished, ctx.needs.energy >= config.bedtimeEnergy {
            interrupt(with: back.hobby, duration: max(back.left, config.shortestReturn))
            return current
        }
        if current == .sleep && ctx.needs.energy < (ctx.sleepy ? config.napEnergy : config.wakeEnergy) {
            remaining = 10
            return nil
        }
        if let next = followUp(after: current, ctx) {
            let breather = current.exertion == .hard && next == .sit
            // Catching its breath and digesting take moments, whatever you're doing.
            let brief = next == .sit
            let picked = start(next, engaged: engaged || brief)
            if ctx.sleepy, picked == .sleep { remaining = random(in: config.naps) }
            catchingBreath = breather
            return picked
        }
        let pick = choose(ctx)
        return start(pick == .read && ctx.needs.energy < ctx.lowThreshold ? .readSleep : pick, engaged: engaged)
    }

    /// What naturally comes next, if anything: a breather after running, a sit after eating,
    /// a yawn before bed and after waking, or more of the same hobby.
    func followUp(after b: Behavior, _ ctx: BrainContext) -> Behavior? {
        let n = ctx.needs
        if b.exertion == .hard { return .sit }
        if b == .eat || b == .drink { return .sit }
        // Up from a nap on a low battery it does something quiet first.
        if b == .yawn { return n.energy < 40 || (ctx.sleepy && !hasJustSlept) ? .sleep : nil }
        if b == .sleep { return .yawn }
        if n.energy < config.bedtimeEnergy && !b.countsAsSleep { return .yawn }
        if ctx.sleepy, !b.countsAsSleep, random() < config.sleepyYawns { return .yawn }
        if Behavior.hobbies.contains(b), config.calmDurations[b] != nil, !isEngaged(ctx), random() < config.hobbyStickiness {
            return b
        }
        return nil
    }

    private func start(_ next: Behavior, engaged: Bool) -> Behavior {
        hasJustSlept = current == .sleep
        current = next
        unfinished = nil
        catchingBreath = false
        readElapsed = 0
        readRolled = false
        let range = (engaged ? nil : config.calmDurations[next]) ?? config.durations[next] ?? 3...8
        remaining = random(in: range)
        return next
    }

    public func interrupt(with behavior: Behavior, duration: TimeInterval) {
        if !Behavior.interludes.contains(behavior) {
            unfinished = nil
        } else if Behavior.hobbies.contains(current), current != .playBall {
            unfinished = (current, remaining)
        } else if !Behavior.interludes.contains(current) {
            unfinished = nil
        }
        hasJustSlept = false
        current = behavior
        catchingBreath = false
        remaining = duration
        readElapsed = 0
        readRolled = false
    }

    /// Gives what it's doing at least this much longer.
    public func extend(to seconds: TimeInterval) { remaining = max(remaining, seconds) }

    public func finishCurrent() {
        remaining = 0
        if current.countsAsSleep { current = .idle }
    }
}

public enum Exertion: Comparable {
    case rest, light, hard
}
