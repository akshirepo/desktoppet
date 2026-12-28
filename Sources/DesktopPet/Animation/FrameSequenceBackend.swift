#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// Plays a pack's frames on one sprite. What plays when is decided elsewhere (`AnimationPlayback` between poses,
/// `Life` within one); this loads it, keeps time and puts the right picture in the right place.
final class FrameSequenceBackend: AnimationBackend {
    let node = SKNode()
    let size: CGSize
    let ball: BallArt?
    private let caught: TimeInterval
    private(set) var movementBounds: CGRect = .zero
    let postures: [AnimState: Posture]
    let available: Set<AnimState>
    let directPairs: Set<[AnimState]>
    var bridgeNames: Set<String> { Set(bridges.keys) }

    private let sprite = SKSpriteNode()
    /// The pet sprite itself, so a neighbouring display can mirror it while the pet straddles a seam.
    var spriteNode: SKSpriteNode { sprite }
    private let shadow = PetShadow()
    private let television: TVScreen?

    private var poses: [AnimState: Clip] = [:]
    /// Named one-shot transitions ("stand>sit", "enter:watch", ...).
    private var bridges: [String: Clip] = [:]
    /// Turning round, from a pose's first frame to a front view.
    private var turns: [AnimState: Clip] = [:]
    private var acts: [AnimState: [String: Clip]] = [:]
    private var lives: [AnimState: Life] = [:]
    /// Pictures that float up from a pose, by the file they're in.
    private var puffArt: [String: SKTexture] = [:]
    /// Seconds until the next one. Nil in a pose without any.
    private var untilPuff: TimeInterval?

    /// Decoded frames are held to about this much; the loops needed at once (standing, moving, falling, being
    /// picked up) are kept whatever happens.
    private var budget = FrameBudget<String>(limit: 64 << 20)
    private static let keptReady: [AnimState] = [.idle, .walk, .run, .fall, .scared]
    private let loader = DispatchQueue(label: "local.desktoppet.frames", qos: .userInitiated)
    private var loading: Set<String> = []

    private let player = FramePlayer<Clip>()
    /// The pose it's in, or nil during a one-shot. `box` is where the pet is meanwhile, whatever act it does in it.
    private var pose: AnimState?
    private var box: CGRect = .zero
    private var motion = BodyMotion()
    /// How much taller it is than drawn, from the breath it's taking.
    private var breath: CGFloat = 0
    /// How long it has been in this pose or bridge.
    private var shownFor: TimeInterval = 0
    /// It has taken the side it keeps for as long as it's in poses that say so.
    private var onItsSide = false
    private var rng = SystemRandomNumberGenerator()
    var pace = 1.0

    private var facingRight = true
    /// 0 facing right, pi facing left; in between it's mid-turn.
    private var turnAngle: CGFloat = 0
    private static let cardTurnSeconds: CGFloat = 0.18
    /// How much faster it gets to the end of a breath or a page when you start talking.
    private static let hurried = 2.5

    /// What's on the sprite now, so it's only touched when that changes.
    private var shown: (clip: Clip, picture: Int)?
    private(set) var expectedSpriteSize: CGSize = .zero
    private(set) var lastSetSize = ""

    /// The pet as it stands, sits or lies there, facing the way it does. It stays put while it leans, swings or acts.
    var spriteBounds: CGRect {
        facingRight ? box : CGRect(x: -box.maxX, y: box.minY, width: box.width, height: box.height)
    }
    /// Bubbles start just above the top of the current pose, so they sit close over a pet that's lying down too.
    var bubbleHeight: CGFloat { box.maxY + 3 }

    /// `shows` is a folder with things to watch on its TV.
    init(packURL: URL, shows: URL? = nil) throws {
        let manifest = try AnimationManifest.load(from: packURL.appendingPathComponent("manifest.json"))
        let packScale = CGFloat(manifest.scale ?? 1)
        var folders: [String: FrameFolder] = [:]
        /// Poses and transitions that use the same folder share its frames.
        func clip(_ spec: AnimationSpec, for what: String) -> Clip? {
            let folder = folders[spec.folder] ?? FrameFolder(pack: packURL, spec: spec)
            guard let folder else {
                NSLog("DesktopPet: no PNG frames in \(spec.folder) for \(what), skipping")
                return nil
            }
            folders[spec.folder] = folder
            return Clip(spec: spec, folder: folder, packScale: packScale)
        }
        var puffArt: [String: SKTexture] = [:]
        var poses: [AnimState: Clip] = [:], acts: [AnimState: [String: Clip]] = [:], lives: [AnimState: Life] = [:]
        for (key, spec) in manifest.states {
            guard let state = AnimState(rawValue: key) else {
                NSLog("DesktopPet: manifest has unknown state '\(key)', skipping")
                continue
            }
            guard let pose = clip(spec, for: key) else { continue }
            poses[state] = pose
            for name in spec.puffs?.pictures ?? [] where puffArt[name] == nil {
                guard let picture = NSImage(contentsOf: packURL.appendingPathComponent(name)) else { continue }
                let texture = SKTexture(image: picture)
                texture.filteringMode = .nearest
                puffArt[name] = texture
            }
            guard var life = spec.life else { continue }
            let made = (life.acts ?? [:]).compactMapValues { clip(spec.act($0), for: key) }
            life.acts = life.acts?.filter { made[$0.key] != nil }
            acts[state] = made
            lives[state] = Life(life)
        }
        guard let idle = poses[.idle] else { throw AnimationManifestError.missingIdle }
        let missing = AnimState.allCases.filter { poses[$0] == nil }
        if !missing.isEmpty {
            NSLog("DesktopPet: pack has no \(missing.map(\.rawValue).joined(separator: ", ")); using idle for those")
        }
        self.puffArt = puffArt
        self.poses = poses
        self.acts = acts
        self.lives = lives
        let canvas = idle.canvasBounds
        size = canvas.size
        caught = manifest.ball?.after ?? 0
        ball = manifest.ball.flatMap { spec in
            guard let picture = NSImage(contentsOf: packURL.appendingPathComponent(spec.picture)),
                  let pixels = picture.representations.first else { return nil }
            let texture = SKTexture(image: picture)
            texture.filteringMode = .nearest
            let held = spec.held.map { CGPoint(x: canvas.minX + $0[0] * packScale, y: canvas.maxY - $0[1] * packScale) }
                ?? CGPoint(x: 26, y: 30)
            return BallArt(texture: texture, size: CGSize(width: CGFloat(pixels.pixelsWide) * packScale,
                                                          height: CGFloat(pixels.pixelsHigh) * packScale), held: held)
        }
        postures = manifest.postures
        available = manifest.available
        directPairs = manifest.directPairs
        for (name, spec) in manifest.bridges ?? [:] { bridges[name] = clip(spec, for: name) }
        for (key, spec) in manifest.turns ?? [:] {
            if let state = AnimState(rawValue: key) { turns[state] = clip(spec, for: "turn \(key)") }
        }
        // Those that reach out beyond where it lives: over a window's edge, or up into the air for a moment.
        let outside: Set<AnimState> = [.clingSit, .clingHang, .clingPeek, .clingLeft, .clingRight, .trickFlip]
        for (state, pose) in poses where !outside.contains(state) {
            // A pose is measured by its whole canvas, whatever part of it is kept in memory.
            let bounds = pose.canvasBounds
            let mirrored = CGRect(x: -bounds.maxX, y: bounds.minY, width: bounds.width, height: bounds.height)
            movementBounds = movementBounds.union(bounds).union(mirrored)
        }
        television = poses[.watch].flatMap { watch in watch.spec.screen.flatMap { TVScreen($0, in: watch, shows: shows) } }
        budget.pinned = Set(Self.keptReady.compactMap { poses[$0]?.folder.name })
        node.addChild(sprite)
        if let television { sprite.addChild(television.node) }
        node.addChild(shadow.node)                // drawn underneath
        play(.idle)
        guard shown != nil else { throw AnimationManifestError.missingIdle }
        prepare(Self.keptReady.map(Art.state))
    }

    func bounds(for state: AnimState) -> CGRect { (poses[state] ?? poses[.idle])?.canvasBounds ?? .zero }

    private func clip(for state: AnimState) -> Clip? { poses[state] ?? poses[state.base] ?? poses[.idle] }

    // MARK: Loading

    /// The clip's frames, decoding them now if they aren't in memory.
    private func load(_ clip: Clip) {
        if clip.folder.textures == nil { clip.folder.install(clip.folder.decode()) }
        noteUse(clip.folder)
    }

    private func noteUse(_ folder: FrameFolder) {
        let dropped = Set(budget.use(folder.name, bytes: folder.bytes))
        guard !dropped.isEmpty else { return }
        for clip in allClips where dropped.contains(clip.folder.name) { clip.folder.drop() }
    }

    private var allClips: [Clip] {
        Array(poses.values) + Array(bridges.values) + Array(turns.values) + acts.values.flatMap(\.values)
    }

    /// Decodes what isn't in memory in the background, so playing it doesn't hold up the main thread.
    @discardableResult
    func prepare(_ art: [Art]) -> Bool {
        let needed = art.compactMap { art -> Clip? in
            switch art {
            case .state(let state): return clip(for: state)
            case .bridge(let name): return bridges[name]
            }
        }
        // Turning round can happen at any moment of a pose that has it drawn.
        let extra = art.compactMap { art -> Clip? in if case .state(let s) = art { return turns[s] } else { return nil } }
        let ready = needed.allSatisfy { $0.folder.textures != nil }
        if !ready { budget.wanted = Set((needed + extra).map(\.folder.name)).union(current) }
        fetch(needed + extra)
        return ready
    }

    /// The folders of the pose it's in, which mustn't make room for anything while it's on screen.
    private var current: Set<String> {
        Set([player.take?.art, pose.flatMap(clip(for:)), pose.flatMap { turns[$0] }].compactMap { $0?.folder.name })
    }

    private func fetch(_ clips: [Clip]) {
        for clip in clips where clip.folder.textures == nil {
            let folder = clip.folder
            guard loading.insert(folder.name).inserted else { continue }
            loader.async { [weak self] in
                let decoded = folder.decode()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.loading.remove(folder.name)
                    guard folder.textures == nil else { return }
                    folder.install(decoded)
                    self.noteUse(folder)
                }
            }
        }
    }

    // MARK: Playing

    func play(_ state: AnimState) {
        guard let clip = clip(for: state) else { return }
        load(clip)
        let reel = clip.reel
        guard !reel.pictures.isEmpty else { return }
        let life = lives[state]
        life?.settle()
        let onward = { [weak self] in self?.following(clip, life) }
        // The same thing from an emptier bowl: it finishes the mouthful it has first.
        if let pose, pose != state, pose.base == state.base, clip.spec.loop, player.isLooping {
            self.pose = state
            player.thenLoop(onward)
            return
        }
        start(in: state, box: clip.box)
        let first = FramePlayer.Take(clip, life?.holdsStill == true ? .hold(reel.pictures[0], for: 0.05) : life?.round(of: reel) ?? reel)
        if clip.spec.loop {
            player.loop(first, next: onward)
        } else {
            player.once(first)
        }
        show()
    }

    /// What a loop does when a round of it ends.
    private func following(_ clip: Clip, _ life: Life?) -> FramePlayer<Clip>.Take? {
        load(clip)
        let reel = clip.reel
        guard let life, let pose, let first = reel.pictures.first else { return .init(clip, reel) }
        switch life.next(isReady: { acts[pose]?[$0]?.folder.textures != nil }) {
        case .round:
            return .init(clip, life.round(of: reel))
        case .rest(let seconds):
            return .init(clip, .hold(first, for: seconds))
        case .act(let name):
            guard let act = acts[pose]?[name] else { return .init(clip, reel) }
            load(act)
            return .init(act, life.act(act.reel))
        case .listen(let part):
            guard let act = acts[pose]?[Life.listen] else { return .init(clip, reel) }
            load(act)
            let whole = act.reel
            let frames = life.spec.acts?[Life.listen]?.frames(of: part, count: whole.pictures.count)
            return .init(act, life.act(frames.map(whole.part) ?? whole))
        }
    }

    func playOnce(_ state: AnimState, completion: @escaping () -> Void) -> TimeInterval? {
        clip(for: state).flatMap { playOnce($0, eased: false, completion: completion) }
    }

    func playBridge(_ name: String, completion: @escaping () -> Void) -> TimeInterval? {
        bridges[name].flatMap { playOnce($0, eased: $0.spec.timed != true, completion: completion) }
    }

    private func playOnce(_ clip: Clip, eased: Bool, completion: @escaping () -> Void) -> TimeInterval? {
        load(clip)
        let reel = eased ? clip.reel.eased() : clip.reel
        guard !reel.pictures.isEmpty else { return nil }
        start(in: nil, box: clip.box)
        player.once(.init(clip, reel), done: completion)
        show()
        return reel.duration
    }

    private func start(in pose: AnimState?, box: CGRect) {
        // A turn drawn for the last pose has nothing to turn in this one.
        if turning != nil { turnAngle = facingRight ? 0 : .pi }
        self.pose = pose
        self.box = box
        shownFor = 0
        pace = 1
        untilPuff = pose.flatMap(clip(for:))?.spec.puffs?.wait(using: &rng)
    }

    func timeToCycleBoundary(parts: Int) -> TimeInterval? { player.timeToBreak(parts: parts) }

    var isPlayedOut: Bool { !player.isLooping && player.progress >= 1 }

    func holdStill(_ on: Bool) { for life in lives.values { life.holdsStill = on } }

    var isWaiting: Bool { pose.flatMap { lives[$0] }?.holdsStill == true && player.take?.reel.pictures.count == 1 }

    func meeting(in state: AnimState) -> (at: CGPoint, after: TimeInterval)? {
        guard let clip = poses[state], let point = clip.spec.meet.flatMap(clip.point) else { return nil }
        return (point, clip.spec.touchesAfter)
    }

    func want(_ act: String) { pose.flatMap { lives[$0] }?.want(act) }

    func notice(_ toward: Toward) { pose.flatMap { lives[$0] }?.notice(toward) }

    func listen(_ on: Bool) {
        for life in lives.values { life.isListening = on }
        // Holding on to a window it has its hooves full, so it just looks.
        if on, let life = pose.flatMap({ lives[$0] }), !life.canListen { life.notice(.up) }
    }

    func advance(dt: TimeInterval, body: Body) {
        motion.step(dt: dt, body: body, grip: size.height * 0.8)
        var hurry = 1.0
        if let pose, let life = lives[pose] {
            life.advance(dt)
            if let name = life.upcoming, let act = acts[pose]?[name], act.folder.textures == nil {
                budget.wanted.formUnion(current.union([act.folder.name]))
                fetch([act])
            }
            // It noticed you while it was just standing there: it doesn't finish standing there first.
            if let name = life.noticed, player.take?.reel.pictures.count == 1, acts[pose]?[name]?.folder.textures != nil {
                player.skip()
            }
            // The other pet is waiting: it breathes out and it's ready.
            if life.holdsStill, player.take?.art === clip(for: pose), !isWaiting { hurry = Self.hurried }
            // Nor does it stay with its ear up once you've stopped.
            if life.hasHeard, let take = player.take, player.picture == take.reel.pictures.first { player.skip() }
            if life.isWanted, acts[pose]?[Life.listen]?.folder.textures != nil {
                if player.take?.reel.pictures.count == 1 { player.skip() } else { hurry = Self.hurried }
            }
        }
        puff(dt)
        shownFor += dt
        player.speed = pace * hurry
        player.advance(dt)
        breathe(dt)
        show()
        // It leans in when something starts.
        if television?.advance(dt, on: isTVOn, mirrored: mirrored) == true { lives[.watch]?.want("lean") }
        // The shadow is under what's drawn, whichever way that faces.
        let feet = shown.flatMap { $0.clip.footing(of: $0.picture) }
        shadow.follow(mirrored ? feet.map { -$0.upperBound ... -$0.lowerBound } : feet, dt: dt)
    }

    /// Its chest goes with the breath that's drawn, and lets go when it does something else halfway through.
    private func breathe(_ dt: TimeInterval) {
        var full = 0.0
        if let pose, let swell = lives[pose]?.spec.swell, let take = player.take, take.art === clip(for: pose),
           take.reel.pictures.count > 1 {
            full = min(max(swell, 0), 0.1) * LifeSpec.lungs(at: player.progress)
        }
        breath += (full - breath) * min(1, dt * 12)
        if abs(breath) < 0.0004 { breath = 0 }
    }

    func setShadow(drop: CGFloat?) { shadow.drop = drop }

    // MARK: Floating up

    var puffPoint: CGPoint? {
        guard let clip = pose.flatMap(clip(for:)), let place = clip.spec.puffs?.from.randomElement(),
              let point = clip.point(place) else { return nil }
        return facingRight ? point : CGPoint(x: -point.x, y: point.y)
    }

    /// Sends up the next note when it's time. It never turns with the pet, so it's never drawn backwards.
    private func puff(_ dt: TimeInterval) {
        guard let left = untilPuff, let clip = pose.flatMap(clip(for:)), let puffs = clip.spec.puffs else { return }
        untilPuff = left - dt
        guard left <= dt else { return }
        untilPuff = puffs.wait(using: &rng)
        guard let texture = puffs.pictures?.randomElement().flatMap({ puffArt[$0] }), let start = puffPoint else { return }
        let size = texture.size()
        let sprite = SKSpriteNode(texture: texture, size: CGSize(width: size.width * clip.scale, height: size.height * clip.scale))
        sprite.position = start
        Effects.drift(sprite, on: node)
    }

    /// Its hooves, or its mouth, are there a little way into the catch.
    var drawsBall: Bool {
        if let pose { return pose == .holdBall || pose == .kick }
        guard let clip = bridges[Bridge.pair(.roam, .holdBall)], player.take?.art === clip else { return false }
        return shownFor >= caught
    }

    // MARK: Watching TV

    /// The TV is there with a picture on it: while it watches, and for a bit of settling down and getting up.
    private var isTVOn: Bool {
        if let pose { return pose == .watch }
        guard let take = player.take, let on = poses[.watch]?.spec.screen?.on else { return false }
        if take.art === bridges[Bridge.enter(.watch)] { return player.frame >= on - 1 }
        if take.art === bridges[Bridge.exit(.watch)] { return take.reel.pictures.count - 1 - player.frame >= on - 1 }
        return false
    }

    var tv: CGRect? {
        guard let television, pose == .watch else { return nil }
        let r = television.frame
        return facingRight ? r : CGRect(x: -r.maxX, y: r.minY, width: r.width, height: r.height)
    }

    func zap() { television?.zap() }

    // MARK: Turning round

    /// Mid-turn in a pose that has it drawn: that clip.
    private var turning: Clip? {
        guard turnAngle > 0, turnAngle < .pi, let pose, let clip = turns[pose], clip.folder.textures != nil else { return nil }
        return clip
    }

    private var mirrored: Bool { turnAngle > .pi / 2 }

    /// Turns to face the other way. Animated, it turns round the way it's drawn, or for a pose without that it squashes
    /// flat and opens out again like a card. A turn reversed halfway just turns back.
    func setFacing(right: Bool, animated: Bool, dt: TimeInterval) {
        let keeps = player.take?.art.spec.keepsSide == true
        if keeps && onItsSide { return }
        onItsSide = keeps
        facingRight = right
        let target: CGFloat = right ? 0 : .pi
        guard turnAngle != target else { return }
        // Seen from the front there's nothing to turn, and a move that hasn't shown more than its first frame can
        // still set off the other way.
        let front = player.take?.art.spec.front == true || (pose == nil && player.frame == 0)
        if !animated || front {
            turnAngle = target
        } else {
            let turn = pose.flatMap { turns[$0] }.flatMap { $0.folder.textures == nil ? nil : $0 }
            let seconds = turn.map { 2 * CGFloat($0.reel.duration) } ?? Self.cardTurnSeconds
            let step = .pi / seconds * CGFloat(min(max(dt, 0), 0.05))
            turnAngle += max(-step, min(step, target - turnAngle))
            // Round it goes on from the first step.
            if turnAngle == target, turn != nil, let pose { play(pose) }
        }
        show()
    }

    // MARK: Drawing

    private func show() {
        if let turn = turning {
            let reel = turn.reel, count = reel.pictures.count
            let way = (mirrored ? .pi - turnAngle : turnAngle) / (.pi / 2)
            put(turn, picture: reel.pictures[min(count - 1, Int(way * CGFloat(count)))])
        } else if let clip = player.take?.art, let picture = player.picture {
            put(clip, picture: picture)
        }
        let turn: CGFloat
        if turning != nil {
            turn = mirrored ? -1 : 1
        } else {
            // Never quite edge-on, so it always has a width.
            let x = cos(turnAngle)
            turn = abs(x) < 0.06 ? (facingRight ? 0.06 : -0.06) : x
        }
        sprite.xScale = turn * motion.widen * (1 + breath * 0.4)
        sprite.yScale = motion.stretch * (1 + breath)
        sprite.zRotation = motion.angle
        // Turned around a point above the feet, the feet move.
        sprite.position = CGPoint(x: motion.pivot * sin(motion.angle),
                                  y: motion.pivot * (1 - cos(motion.angle)) + motion.lift)
    }

    private func put(_ clip: Clip, picture: Int) {
        guard shown?.clip !== clip || shown?.picture != picture else { return }
        guard let textures = clip.folder.textures, textures.indices.contains(picture) else { return }
        let isNew = shown?.clip !== clip
        shown = (clip, picture)
        sprite.texture = textures[picture]
        guard isNew else { return }
        // SKSpriteNode.size is the on-screen size (it already includes xScale/yScale), so it's set at scale 1 and the
        // scales only carry the turn and the stretch. Frames in a folder share one size, the folder's crop box, and
        // the anchor puts that box where it sits in the full canvas.
        sprite.anchorPoint = clip.layout.anchor
        sprite.xScale = 1
        sprite.yScale = 1
        sprite.size = clip.size
        expectedSpriteSize = clip.size
        lastSetSize = "\(Int(clip.size.width))x\(Int(clip.size.height)) \(clip.folder.name)"
    }
}
#endif
