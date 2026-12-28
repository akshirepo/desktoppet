#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Two pets on one screen: when they do something together, where each of them stands for it, and what comes when.
/// Like `PetMind` it knows nothing about drawing. It gets to see both of them and gives them their cues.
public final class Duo {
    public enum Scene: String, CaseIterable {
        /// They walk up to each other and touch noses.
        case nuzzle
        /// The ball goes to and fro between them.
        case pass
        /// One runs off with the other after it, and then the other way round.
        case tag
        case watchTV, read, music, nap

        public var title: String {
            switch self {
            case .nuzzle: return "Touch Noses"
            case .pass: return "Pass the Ball"
            case .tag: return "Play Tag"
            case .watchTV: return "Watch TV"
            case .read: return "Read"
            case .music: return "Listen to Music"
            case .nap: return "Take a Nap"
            }
        }

        /// What each of them does for it, for the quiet ones that are just that, side by side.
        var hobby: Behavior? {
            switch self {
            case .watchTV: return .watchTV
            case .read: return .read
            case .music: return .music
            case .nap: return .sleep
            case .nuzzle, .pass, .tag: return nil
            }
        }

        /// Not again for this long, of their own accord.
        var rest: TimeInterval { hobby == nil ? 7 * 60 : 12 * 60 }
    }

    /// One of them, as far as the other is concerned. Lengths are in points, as big as it's drawn now.
    public struct One {
        public var behavior: Behavior
        public var x: CGFloat
        /// What it stands on. Nil in the air, in your hand or away behind the edge.
        public var floor: FloorSegment?
        public var facingRight = true
        /// Nothing keeps it, and it's a good time to be lively.
        public var isFree = false
        /// Nothing keeps it from something quiet.
        public var isAtEase = false
        public var isMoving = false
        /// It has got to where it was told to go and stands there.
        public var isThere = false
        /// It holds still, all set for what it was told comes next.
        public var isReady = false
        /// What it was told to do has been played to the end.
        public var isDone = false
        public var energy = 80.0
        /// How much bigger or smaller than usual it's drawn.
        public var scale: CGFloat = 1
        /// From its feet to where its nose touches the other's, and how long after it starts leaning over they do.
        public var nose: CGFloat = 38
        public var touch: TimeInterval = 1
        /// From its feet to the ball it's about to kick, and how long after it starts its foot gets there.
        public var foot: CGFloat = 41
        public var contact: TimeInterval = 0.42

        public init(behavior: Behavior, x: CGFloat, floor: FloorSegment?) {
            self.behavior = behavior
            self.x = x
            self.floor = floor
        }

        /// In the middle of something it won't get up from for a bit of fun.
        var isSettled: Bool { Behavior.hobbies.contains(behavior) || behavior.countsAsSleep }
    }

    /// What's special about right now.
    public struct Setting {
        /// The scenes both have the art for.
        public var scenes: Set<Scene> = Set(Scene.allCases)
        /// You're playing with one of them.
        public var isLively = false
        public var musicOn = false

        public init() {}
    }

    public enum Cue: Equatable {
        /// Off to `x`, on foot or running. There it turns that way and waits, in this pose if there is one.
        case go(Int, to: CGFloat, facingRight: Bool, running: Bool, then: AnimState?)
        case pose(Int, AnimState)
        /// Hold still as soon as you can, all set for this one. Nil: carry on as usual.
        case getSet(Int, AnimState?)
        case begin(Int, Behavior, for: TimeInterval)
        /// Watch the other one's TV, not one of your own.
        case watchAlong(Int, for: TimeInterval)
        /// Stay with it a while longer: you have company.
        case linger(Int, for: TimeInterval)
        case say(Int, mood: String)
        case hearts
        /// It hops for joy as soon as it can.
        case cheer(Int)
        case tagged(Int)
        case ballOut(of: Int)
        case kicked(Int)
        case ballAway
        case enjoyed(Int)
        /// Make a little room.
        case aside(Int, to: CGFloat)
        case trick(Int, Trick)
        /// That was it: go on with whatever you like.
        case part(Int)
    }

    /// Where the ball is while they pass it.
    public struct BallSpot: Equatable {
        public var x: CGFloat
        public var height: CGFloat
        /// How far it has rolled, in radians.
        public var angle: CGFloat
    }

    private enum Stage: Equatable {
        case gathering, facing, touching, parting
        case dropping, passing, cheering
        case running, tagging
        case greeting
        case settled
    }

    private struct Story {
        /// Nil when one of them just comes over to where you're petting the other.
        var scene: Scene?
        var stage = Stage.gathering
        /// Those who have a part in it that isn't something they'd do anyway.
        var cast: Set<Int> = [0, 1]
        /// Seconds since the stage began.
        var t: TimeInterval = 0
        /// Those who have begun with what this stage is about.
        var begun: Set<Int> = []
        /// The one that starts it: has the TV, brings out the ball, runs first.
        var lead = 0
        var length: TimeInterval = 0
        /// Where the one that's being chased runs to.
        var target: CGFloat = 0
        /// Rounds to go.
        var left = 0
        var done = false
    }

    private struct Rally {
        var kicker: Int
        /// When its foot gets to the ball, on the story's clock.
        var kick: TimeInterval
        var isKicking = false
        var flight: (from: CGFloat, to: CGFloat, seconds: TimeInterval, height: CGFloat)?
        var left: Int
    }

    private var story: Story?
    private var rally: Rally?
    public private(set) var ball: BallSpot?
    private var untilIdea: TimeInterval = 9
    private var haveMet = false
    /// One of them has settled down to something and the other may well join it, in so many seconds.
    private var invitation: (host: Int, hobby: Behavior, left: TimeInterval)?
    private var crowded: TimeInterval = 0
    private var before: [Behavior] = [.idle, .idle]
    private var restUntil: [Scene: TimeInterval] = [:]
    private var jealousAt: TimeInterval = -.infinity
    private var now: TimeInterval = 0
    private var wanted: (scene: Scene, until: TimeInterval, isOnItsWay: Bool)?
    private var copies: (who: Int, trick: Trick, left: TimeInterval)?
    private var copiedAt: TimeInterval = -.infinity
    private var petted: Int?
    private var rng: any RandomNumberGenerator

    public init(rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) { self.rng = rng }

    public var isPlaying: Bool { story.map { $0.stage != .settled } ?? false }
    /// That one is watching the other one's TV.
    public func sharesTV(_ i: Int) -> Bool { story.map { $0.stage == .settled && $0.lead != i } ?? false }
    /// For the log.
    public var doing: String { story.map { "\($0.scene?.rawValue ?? "me too") \($0.stage)" } ?? "-" }

    private func random(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(rng.next() >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
    private func chance(_ p: Double) -> Bool { random(0...1) < p }

    // MARK: What happens to them

    /// You asked for it, from the menu.
    public func ask(for scene: Scene) { wanted = (scene, now + 30, false) }

    /// You petted that one. The other would like some of that.
    public func petted(_ i: Int) { petted = i }

    /// It did a trick, and the other one has seen it.
    public func did(_ trick: Trick, _ i: Int) {
        // Not back again: one of them is copying already.
        guard copies == nil, now - copiedAt > 12, chance(0.6) else { return }
        copies = (1 - i, trick, random(0.5...1.2))
    }

    // MARK: Every tick

    public func update(dt: TimeInterval, _ pets: [One], _ setting: Setting = .init()) -> [Cue] {
        guard pets.count == 2 else { return [] }
        now += dt
        defer {
            before = pets.map(\.behavior)
            petted = nil
        }
        var cues: [Cue] = []
        if story != nil {
            cues += play(dt, pets, setting)
        } else {
            cues += direct(dt, pets, setting)
        }
        return cues
    }

    // MARK: Ideas

    private func direct(_ dt: TimeInterval, _ pets: [One], _ setting: Setting) -> [Cue] {
        if let wish = wanted { return grant(wish, pets, setting) }
        if let i = petted, now - jealousAt > 40, pets[1 - i].isFree, !pets[1 - i].isSettled, sameFloor(pets), chance(0.6) {
            jealousAt = now
            return comeOver(1 - i, pets)
        }
        if var copy = copies {
            copy.left -= dt
            copies = copy.left > 0 ? copy : nil
            if copy.left <= 0, pets[copy.who].isFree, !pets[copy.who].isSettled {
                copiedAt = now
                return [.trick(copy.who, copy.trick)]
            }
        }
        if let cue = makeRoom(dt, pets) { return [cue] }
        if let cues = join(dt, pets, setting) { return cues }
        untilIdea -= dt
        guard untilIdea <= 0 else { return [] }
        guard pets.allSatisfy({ $0.isFree && !$0.isSettled }), sameFloor(pets) else {
            untilIdea = 5
            return []
        }
        untilIdea = setting.isLively ? random(25...60) : random(90...240)
        return pick(pets, setting).flatMap { start($0, pets) } ?? []
    }

    private func sameFloor(_ pets: [One]) -> Bool {
        guard let a = pets[0].floor, let b = pets[1].floor else { return false }
        return a.kind == b.kind && abs(a.y - b.y) < 2 && a.contains(x: b.minX + b.width / 2)
    }

    /// Two that have only just met touch noses first.
    private func pick(_ pets: [One], _ setting: Setting) -> Scene? {
        if !haveMet, setting.scenes.contains(.nuzzle) { return .nuzzle }
        let energy = pets.map(\.energy).min() ?? 0
        let wishes: [(Scene, Double)] = [
            (.nuzzle, 3), (.tag, energy > 45 ? 2 : 0), (.pass, energy > 40 ? 2.5 : 0),
            (.watchTV, 1), (.read, 0.7), (.music, setting.musicOn ? 3 : 0.7), (.nap, energy < 55 ? 2.5 : 0),
        ].filter { setting.scenes.contains($0.0) && (restUntil[$0.0] ?? 0) <= now }
        var roll = random(0...1) * wishes.reduce(0) { $0 + $1.1 }
        for (scene, weight) in wishes where weight > 0 {
            roll -= weight
            if roll <= 0 { return scene }
        }
        return nil
    }

    /// You picked it, so it needn't wait for a good moment. They come down to the same floor for it first if they have to.
    private func grant(_ wish: (scene: Scene, until: TimeInterval, isOnItsWay: Bool), _ pets: [One], _ setting: Setting) -> [Cue] {
        guard now < wish.until, setting.scenes.contains(wish.scene) else {
            wanted = nil
            return []
        }
        if sameFloor(pets), pets.allSatisfy(\.isAtEase), let cues = start(wish.scene, pets) {
            wanted = nil
            return cues
        }
        guard !wish.isOnItsWay, !sameFloor(pets), pets.allSatisfy(\.isAtEase) else { return [] }
        wanted?.isOnItsWay = true
        return [.begin(0, .goHome, for: 30), .begin(1, .goHome, for: 30)]
    }

    /// One has sat down to its book: the other may come and sit with it.
    private func join(_ dt: TimeInterval, _ pets: [One], _ setting: Setting) -> [Cue]? {
        for i in 0...1 where pets[i].behavior != before[i] {
            if invitation?.host == i { invitation = nil }
            // There's a TV on already. Two of them would be silly.
            if pets[i].behavior == .watchTV, pets[1 - i].behavior == .watchTV, setting.scenes.contains(.watchTV), sameFloor(pets),
               let cues = settle(.watchTV, pets, host: 1 - i) { return cues }
            guard Scene.allCases.contains(where: { $0.hobby == pets[i].behavior }), chance(0.65) else { continue }
            invitation = (i, pets[i].behavior, random(4...10))
        }
        guard var open = invitation else { return nil }
        open.left -= dt
        invitation = open
        guard open.left <= 0 else { return nil }
        invitation = nil
        let guest = pets[1 - open.host]
        guard let scene = Scene.allCases.first(where: { $0.hobby == open.hobby }), setting.scenes.contains(scene),
              guest.isAtEase, !guest.isSettled, sameFloor(pets), scene != .nap || guest.energy < 85 else { return nil }
        return settle(scene, pets, host: open.host)
    }

    /// Two that have stopped in the same spot: the one with the least to get up for steps aside.
    private func makeRoom(_ dt: TimeInterval, _ pets: [One]) -> Cue? {
        let close = (pets.allSatisfy(\.isSettled) ? 40 : 66) * max(pets[0].scale, pets[1].scale)
        guard sameFloor(pets), abs(pets[0].x - pets[1].x) < close, !pets[0].isMoving, !pets[1].isMoving else {
            crowded = 0
            return nil
        }
        crowded += dt
        guard crowded > 1.5, let floor = pets[0].floor else { return nil }
        let willing = [0, 1].filter { pets[$0].isAtEase }.sorted { !pets[$0].isSettled && pets[$1].isSettled }
        guard let i = willing.first else { return nil }
        crowded = 0
        let other = pets[1 - i].x, far = CGFloat(random(1.5...2.6)) * close
        let away: CGFloat = pets[i].x == other ? (chance(0.5) ? 1 : -1) : pets[i].x > other ? 1 : -1
        let spot = [other + away * far, other - away * far].first { floor.contains(x: $0) }
        return spot.map { .aside(i, to: $0) }
    }

    // MARK: Taking their places

    private func start(_ scene: Scene, _ pets: [One]) -> [Cue]? {
        restUntil[scene] = now + scene.rest
        haveMet = haveMet || scene == .nuzzle
        if scene.hobby != nil { return settle(scene, pets, host: nil) }
        if scene == .tag { return startTag(pets) }
        let left = pets[0].x <= pets[1].x ? 0 : 1, right = 1 - left
        let (a, b) = scene == .nuzzle ? (pets[left].nose, pets[right].nose) : (pets[left].foot, pets[right].foot)
        let between = scene == .nuzzle ? 0 : CGFloat(random(120...170)) * pets[0].scale
        guard let x = place(gap: a + b + between, pets) else { return nil }
        story = Story(scene: scene, lead: chance(0.5) ? left : right, left: 4 + Int(random(0...4.99)))
        return [.go(left, to: x, facingRight: true, running: false, then: .ready),
                .go(right, to: x + a + b + between, facingRight: false, running: false, then: .ready)]
    }

    /// Where the left one goes so that the other fits in `gap` to its right, about halfway between where they are now.
    private func place(gap: CGFloat, around x: CGFloat? = nil, _ pets: [One]) -> CGFloat? {
        guard let floor = pets[0].floor, floor.width >= gap + 8 else { return nil }
        let middle = x ?? (pets[0].x + pets[1].x) / 2
        return min(max(middle - gap / 2, floor.minX + 4), floor.maxX - 4 - gap)
    }

    /// They give up on getting there after this long.
    private static let longestWay: TimeInterval = 50
    /// Farther than this it runs.
    private static let far: CGFloat = 900

    /// How far apart their feet are when they're side by side at it.
    private static func gap(for scene: Scene) -> CGFloat {
        switch scene {
        case .nap: return 82
        case .watchTV: return 55
        default: return 60
        }
    }

    /// Side by side. With a `host` that has begun already only the other one moves.
    private func settle(_ scene: Scene, _ pets: [One], host: Int?) -> [Cue]? {
        guard let floor = pets[0].floor else { return nil }
        let gap = Self.gap(for: scene) * max(pets[0].scale, pets[1].scale)
        let length = random(scene == .nap ? 120...240 : 100...260)
        restUntil[scene] = now + scene.rest
        // With no room behind the one that has the TV, both take new places right there.
        if let host, scene != .watchTV || floor.contains(x: pets[host].x - (pets[host].facingRight ? gap : -gap)) {
            let guest = 1 - host, ahead: CGFloat = pets[host].facingRight ? 1 : -1
            // The TV is in front of the one who has it, so the other sits behind. Otherwise they face each other.
            let front = pets[host].x + ahead * gap, back = pets[host].x - ahead * gap
            let spots = scene == .watchTV ? [back] : floor.contains(x: front) ? [front] : [back]
            guard let x = spots.first(where: floor.contains(x:)) else { return nil }
            story = Story(scene: scene, cast: [guest], lead: host, length: length)
            return [.linger(host, for: length + 15), .go(guest, to: x, facingRight: x == back ? ahead > 0 : ahead < 0,
                                                         running: abs(x - pets[guest].x) > Self.far, then: nil)]
        }
        guard let x = place(gap: gap, around: host.map { pets[$0].x }, pets) else { return nil }
        let left = pets[0].x <= pets[1].x ? 0 : 1, right = 1 - left
        var story = Story(scene: scene, length: length)
        guard scene == .watchTV else {
            self.story = story
            return [.go(left, to: x, facingRight: true, running: false, then: nil),
                    .go(right, to: x + gap, facingRight: false, running: false, then: nil)]
        }
        let toTheRight = chance(0.5)
        story.lead = toTheRight ? right : left
        self.story = story
        return [.go(left, to: x, facingRight: toTheRight, running: false, then: nil),
                .go(right, to: x + gap, facingRight: toTheRight, running: false, then: nil)]
    }

    private func comeOver(_ i: Int, _ pets: [One]) -> [Cue] {
        guard let floor = pets[i].floor else { return [] }
        let other = pets[1 - i], side: CGFloat = pets[i].x > other.x ? 1 : -1, gap = 74 * other.scale
        guard let x = [other.x + side * gap, other.x - side * gap].first(where: floor.contains(x:)) else { return [] }
        story = Story(scene: nil, cast: [i], lead: i)
        return [.go(i, to: x, facingRight: x < other.x, running: abs(x - pets[i].x) > 120, then: nil)]
    }

    // MARK: Scenes

    private func enter(_ stage: Stage) {
        story?.stage = stage
        story?.t = 0
        story?.begun = []
        story?.done = false
    }

    /// It's over, or something came up for one of them: whoever still stands there is let go.
    private func end(_ pets: [One], _ last: [Cue] = []) -> [Cue] {
        let cast = story?.cast ?? []
        let hadBall = ball != nil
        story = nil
        rally = nil
        ball = nil
        return (hadBall ? [.ballAway] : []) + last + cast.sorted().filter { pets[$0].behavior == .together }.map { .part($0) }
    }

    private func play(_ dt: TimeInterval, _ pets: [One], _ setting: Setting) -> [Cue] {
        guard var s = story else { return [] }
        s.t += dt
        story = s
        if s.stage == .settled {
            // You'd rather see something else.
            if let wish = wanted, wish.scene != s.scene {
                let cues = grant(wish, pets, setting)
                if !cues.isEmpty { return cues }
            }
            // The one with the TV got up, and took it along.
            if pets[s.lead].behavior != .watchTV, pets[1 - s.lead].behavior == .watchTV {
                story = nil
                return [.part(1 - s.lead)]
            }
            if pets[1 - s.lead].behavior != .watchTV { story = nil }
            return []
        }
        // You picked one of them up, or fed it, or it fell: the other one isn't left standing there.
        guard s.cast.allSatisfy({ pets[$0].behavior == .together }) else { return end(pets) }
        if s.scene?.hobby != nil, s.cast.count == 1, pets[s.lead].behavior != s.scene?.hobby { return end(pets) }
        guard s.t < (s.stage == .gathering ? Self.longestWay : 25) else { return end(pets) }
        switch s.stage {
        case .gathering:
            guard s.cast.allSatisfy({ pets[$0].isThere }) else { return [] }
            return arrived(s, pets)
        case .facing: return face(s, pets)
        case .touching: return touch(s, pets)
        case .parting:
            guard s.t > s.length else { return [] }
            return end(pets, chance(0.5) ? [.say(s.lead, mood: "friend")] : [])
        case .dropping: return drop(s, pets)
        case .passing: return pass(dt, s, pets)
        case .cheering: return s.t > 1.8 ? end(pets) : []
        case .running, .tagging: return chase(s, pets)
        case .greeting, .settled: return []
        }
    }

    private func arrived(_ s: Story, _ pets: [One]) -> [Cue] {
        guard let scene = s.scene else {
            story = nil
            return [.begin(s.lead, .greet, for: 2.8), .say(s.lead, mood: "meToo"), .hearts]
        }
        if let hobby = scene.hobby {
            story = nil
            guard scene == .watchTV else { return s.cast.sorted().map { .begin($0, hobby, for: s.length) } }
            story = s
            enter(.settled)
            // The guest gets up first, so it's never left looking at nothing.
            return (s.cast.count == 2 ? [.begin(s.lead, .watchTV, for: s.length + 15)] : []) + [.watchAlong(1 - s.lead, for: s.length)]
        }
        enter(scene == .pass ? .dropping : .facing)
        story?.length = random(1...1.8)
        return scene == .pass ? [.ballOut(of: s.lead)] : []
    }

    // MARK: Noses

    private func face(_ s: Story, _ pets: [One]) -> [Cue] {
        if !s.done, s.t > s.length {
            story?.done = true
            return [.getSet(0, .nuzzle), .getSet(1, .nuzzle)]
        }
        guard s.done, pets.allSatisfy(\.isReady) else { return [] }
        enter(.touching)
        return story.map { touch($0, pets) } ?? []
    }

    /// The one that takes longer to lean over goes first, so that their noses get there together.
    private func touch(_ s: Story, _ pets: [One]) -> [Cue] {
        let meet = max(pets[0].touch, pets[1].touch)
        var cues: [Cue] = []
        for i in 0...1 where !s.begun.contains(i) && s.t >= meet - pets[i].touch {
            story?.begun.insert(i)
            cues += [.getSet(i, nil), .pose(i, .nuzzle)]
        }
        if !s.done, s.t >= meet {
            story?.done = true
            return cues + [.hearts, .enjoyed(0), .enjoyed(1)]
        }
        guard s.done, pets.allSatisfy(\.isDone) else { return cues }
        enter(.parting)
        story?.length = random(1.4...2)
        return [.pose(0, .ready), .pose(1, .ready), .cheer(chance(0.5) ? 0 : 1)]
    }

    // MARK: The ball

    private static let dropSeconds = 0.9, dropHeight: CGFloat = 130
    /// How far it rolls for each radian it turns.
    private static let roll: CGFloat = 6

    private func ballX(at i: Int, _ pets: [One]) -> CGFloat { pets[i].x + (pets[i].facingRight ? 1 : -1) * pets[i].foot }

    /// Comes down in front of the one that starts, and bounces twice.
    private func drop(_ s: Story, _ pets: [One]) -> [Cue] {
        let k = min(1, s.t / Self.dropSeconds)
        let (from, to, top): (Double, Double, Double) = k < 0.42 ? (-0.42, 0.42, 1) : k < 0.76 ? (0.42, 0.76, 0.28) : (0.76, 1, 0.07)
        let u = (k - (from + to) / 2) / ((to - from) / 2)
        ball = BallSpot(x: ballX(at: s.lead, pets), height: Self.dropHeight * CGFloat(top * max(0, 1 - u * u)), angle: 0)
        guard k >= 1 else { return [] }
        enter(.passing)
        rally = Rally(kicker: s.lead, kick: pets[s.lead].contact + 0.3, left: s.left)
        return [.getSet(0, .pass), .getSet(1, .pass)]
    }

    private func pass(_ dt: TimeInterval, _ s: Story, _ pets: [One]) -> [Cue] {
        guard var r = rally, let was = ball else { return end(pets) }
        var cues: [Cue] = []
        r.kick -= dt
        if let f = r.flight {
            let k = CGFloat(min(1, max(0, 1 - r.kick / f.seconds)))
            // The last one rolls out, so there's nothing to kick back.
            let x = f.from + (f.to - f.from) * (r.left == 0 ? 1 - (1 - k) * (1 - k) : k)
            ball = BallSpot(x: x, height: f.height * 4 * k * (1 - k), angle: was.angle - (x - was.x) / Self.roll)
        }
        for i in 0...1 where pets[i].isDone && !(r.isKicking && i == r.kicker && r.kick > 0) { cues.append(.pose(i, .ready)) }
        if r.left == 0 {
            if r.kick <= 0 {
                rally = nil
                enter(.cheering)
                return cues + [.enjoyed(0), .enjoyed(1), .getSet(0, nil), .getSet(1, nil), .cheer(0), .cheer(1)]
            }
        } else if !r.isKicking, r.kick <= pets[r.kicker].contact {
            if pets[r.kicker].isReady {
                r.isKicking = true
                cues.append(.pose(r.kicker, .pass))
            } else {
                r.kick = max(r.kick, 0.001) + dt        // the ball waits for it
            }
        } else if r.isKicking, r.kick <= 0 {
            let other = 1 - r.kicker, high = r.left > 1 && chance(0.35)
            let seconds = r.left == 1 ? 1.5 : high ? random(1.05...1.25) : random(0.8...1)
            r.flight = (was.x, ballX(at: other, pets), seconds, high ? CGFloat(random(34...58)) : 0)
            cues.append(.kicked(r.kicker))
            r.kicker = other
            r.kick = seconds
            r.isKicking = false
            r.left -= 1
            // It takes as long as it takes, as long as the ball keeps going.
            story?.t = 0
        }
        rally = r
        return cues
    }

    // MARK: Tag

    private func startTag(_ pets: [One]) -> [Cue]? {
        guard let floor = pets[0].floor, floor.width > 320 else { return nil }
        let first = chance(0.5) ? 0 : 1
        story = Story(scene: .tag, stage: .running, lead: first, left: 2 + Int(random(0...2.99)))
        // The other one only looks up for now.
        let other = 1 - first
        return [.go(other, to: pets[other].x, facingRight: pets[first].x > pets[other].x, running: true, then: .ready)] + run(first, pets)
    }

    /// Off it goes, away from the other one, or right past it when there's no room on that side.
    private func run(_ runner: Int, _ pets: [One]) -> [Cue] {
        guard let floor = pets[runner].floor else { return end(pets) }
        let x = pets[runner].x, right = floor.maxX - x - 70, left = x - floor.minX - 70
        let isOnTheRight = x > pets[1 - runner].x
        let toRight = max(right, left) < 220 || (isOnTheRight ? right : left) < 220 ? right > left : isOnTheRight
        let room = toRight ? right : left
        let far = min(CGFloat(random(260...620)), max(60, room))
        let target = x + (toRight ? far : -far)
        story?.target = target
        return [.go(runner, to: target, facingRight: toRight, running: true, then: .ready)]
    }

    private func chase(_ s: Story, _ pets: [One]) -> [Cue] {
        let runner = s.lead, chaser = 1 - runner
        if s.stage == .running {
            if !s.done {
                // Taken by surprise, it's a moment behind.
                guard s.t > 0.35 else { return [] }
                story?.done = true
                let behind: CGFloat = pets[chaser].x < s.target ? -1 : 1
                return [.go(chaser, to: s.target + behind * 70 * pets[chaser].scale, facingRight: behind < 0, running: true, then: .ready)]
            }
            guard pets[chaser].isThere, pets[runner].isThere else { return [] }
            enter(.tagging)
            story?.left -= 1
            // Caught, it turns round to see who it was.
            return [.tagged(runner), .go(runner, to: pets[runner].x, facingRight: pets[chaser].x > pets[runner].x, running: true, then: .ready)]
        }
        guard s.t > (s.left > 0 ? 0.55 : 0.9) else { return [] }
        guard s.left > 0 else {
            story = nil
            return [.enjoyed(0), .enjoyed(1), .begin(0, .sit, for: random(6...11)), .begin(1, .sit, for: random(6...11)),
                    .say(chaser, mood: "tagged")]
        }
        story?.lead = chaser
        enter(.running)
        return run(chaser, pets)
    }
}
