#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

final class PetController {
    /// What it feels, wants and decides. Everything here only senses for it and acts on what it says.
    let mind: PetMind
    var needs: NeedsEngine { mind.needs }
    var brain: Brain { mind.brain }
    let executor = BehaviorExecutor()
    let world: World
    let body: Body
    let backend: AnimationBackend
    let overlays: OverlayManager

    private let playback: AnimationPlayback
    private var saidRefreshed = false
    /// After you drop it somewhere it stays around that spot (x) until `stayUntil`.
    static let stayPutSeconds: CFTimeInterval = 10 * 60
    private var stayUntil: CFTimeInterval = 0
    private var stayX: CGFloat = 0
    /// Hiding behind a screen edge after being dropped next to it.
    private var peek: EdgePeekSession?

    /// Each display's current Space, to tell which way a switch went (`Spaces`).
    private var spaces: [String: Int] = [:]
    /// The display it's running in on after a Space switch, while it's still past the edge.
    private var enteringScreen: Int?

    /// Coming down after floating by the cursor it's pleased, unless it asked for something and was ignored.
    private var ignoredFloat = false
    /// Whether it was floating down on the last tick, to tell a soft landing from a real one.
    private var wasFloatingDown = false
    private var pressTime: CFTimeInterval = 0
    private var lastDropLook: CFTimeInterval = 0
    /// Debug: runs "Check for Updates" with its answer going to the log and no dialog.
    var onCheckForUpdates: (() -> Void)?
    private let recorder = FrameRecorder()
    /// The current click started on a bubble, so its release isn't a pet.
    private var bubbleTapped = false

    /// When the eating or drinking loop first showed, and when that meal ends.
    private var mealStart: CFTimeInterval?
    private var mealEnd: CFTimeInterval = 0
    /// The behavior that started the current transition.
    private var transitionBehavior: Behavior?
    private var timer: Timer?
    private var timerFPS = 0
    private var worldTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    var onRightClick: ((NSEvent, NSView) -> Void)?
    private var pressPoint: CGPoint?
    private var dragging = false
    private(set) var chaseMe = false
    private var ball: Ball?
    private var ballNode: SKShapeNode?
    let debug = DebugOverlay()
    private var paused = false
    private var screenLocked = false
    private var screensAsleep = false
    private var lastZzz: CFTimeInterval = 0
    private var lastSweat: CFTimeInterval = 0
    let home = HomeTracker(clock: SystemClock())
    let hover = HoverPet()
    private let calls = CallDetector()
    /// Looked up twice a second, with the windows.
    private var idleSeconds: TimeInterval = 0
    private var fullScreen = false
    private var lastClickPet: CFTimeInterval = 0
    let sounds = SoundPlayer()
    private var petSound: SoundPlayer.Effect = .petCorgi
    private var snoreTick = false
    private var stepElapsed: TimeInterval = 0
    private var wasGrounded = true
    private var speech: SpeechLibrary? = Bundle.main.resourceURL
        .flatMap { try? Data(contentsOf: $0.appendingPathComponent("Bubbles/messages.json")) }
        .flatMap { try? SpeechLibrary(data: $0) }
    private var character: Character = .corgi
    private var sadVariant = 0
    private var lastLine: CFTimeInterval = -100
    /// What it says on this visit, and when it last said it.
    private var visitLine: SpeechLibrary.Line?
    private var lastVisitBubble: CFTimeInterval?

    init(needs: NeedsEngine, backend: AnimationBackend) {
        mind = PetMind(needs: needs)
        self.backend = backend
        playback = AnimationPlayback(backend: backend, graph: TransitionGraph(postures: backend.postures, bridges: backend.bridgeNames,
                                                                              direct: backend.directPairs))
        overlays = OverlayManager(corgiNode: backend.node)
        playback.trace = { TransitionLog.append($0) }
        let frames = NSScreen.screens.map(\.visibleFrame)
        world = World(provider: CGWindowListProvider(), screens: frames, bodyBounds: backend.movementBounds)
        world.setScreens(frames, fullFrames: NSScreen.screens.map(\.frame))
        displayScales = Self.physicalScales()
        let vf = HomeTracker.cornerScreenIndex(frames).map { frames[$0] } ?? .zero
        let initial = CGPoint(x: vf.maxX - 80, y: vf.maxY - 100)
        var motion = BodyConfig()
        motion.walkEase = 12             // eases into a walk and glides to a stop instead of snapping
        body = Body(position: nearestPoint(to: initial, in: world.movementScreens), config: motion)
        overlays.input = self
        updateHome()
        executor.onBallCaught = { [weak self] in self?.ballCaught() }
    }

    /// Home is on the primary screen (the one with the menu bar), index 0 in `world.screens`.
    private func updateHome() {
        home.setScreens(world.screens, mainIndex: HomeTracker.cornerScreenIndex(world.screens) ?? 0,
                        bodyBounds: world.bodyBounds)
        executor.home = home.spot
    }

    var hitRect: CGRect {
        let b = backend.spriteBounds, s = drawScale
        return CGRect(x: b.minX * s, y: b.minY * s, width: b.width * s, height: b.height * s)
            .offsetBy(dx: body.position.x, dy: body.position.y)
    }

    /// Point-to-millimetre ratio of each display relative to the built-in one, so the pet is drawn smaller on
    /// a display with big points (a 27" 1440p monitor) and looks the same physical size everywhere.
    private var displayScales: [CGFloat] = []
    /// The scale the pet is drawn at right now; eases toward the display it's on so crossing a seam doesn't pop.
    private var drawScale: CGFloat = 1

    private static func physicalScales() -> [CGFloat] {
        let screens = NSScreen.screens
        let mmPerPoint: [CGFloat?] = screens.map { s in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let mm = CGDisplayScreenSize(n.uint32Value).width
            return mm > 0 && s.frame.width > 0 ? mm / s.frame.width : nil
        }
        let builtIn = screens.indices.first { i in
            (screens[i].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                .map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false
        }
        guard let ref = mmPerPoint[builtIn ?? 0] ?? mmPerPoint.compactMap({ $0 }).min() else {
            return screens.map { _ in 1 }
        }
        return mmPerPoint.map { $0.map { min(1.25, max(0.6, ref / $0)) } ?? 1 }
    }

    /// Logs the details whenever the pet is drawn far bigger or smaller than its normal size, so a size glitch
    /// can be traced from ~/Library/Logs/DesktopPet/transitions.log. At most once a second.
    private var lastSizeLog: CFTimeInterval = 0
    private func checkSpriteSize() {
        let sprite = backend.spriteNode
        // The drinking head-bob squashes it a little, so only a real jump in size counts.
        let h = abs(sprite.size.height)
        let normal = backend.expectedSpriteSize.height
        guard normal > 0, h > normal * 1.6 || h < normal * 0.4 else { return }
        let now = CACurrentMediaTime()
        guard now - lastSizeLog > 1 else { return }
        lastSizeLog = now
        let t = sprite.texture?.size() ?? .zero
        TransitionLog.append("SIZE \(Int(h))pt vs \(Int(normal)) state=\(playback.currentState?.rawValue ?? "nil") "
            + "target=\(playback.transitionTarget?.rawValue ?? "-") behavior=\(brain.current.rawValue) mode=\(body.mode) "
            + "texture=\(Int(t.width))x\(Int(t.height)) size=\(Int(sprite.size.width))x\(Int(sprite.size.height)) "
            + "xs=\(sprite.xScale) ys=\(sprite.yScale) node=\(backend.node.xScale) at \(Int(body.position.x)),\(Int(body.position.y)) "
            + "lastSet=[\(backend.lastSetSize)] actions=\(sprite.hasActions())")
    }

    private func updateDrawScale(dt: TimeInterval) {
        let target = (world.display(at: body.position) ?? enteringScreen).flatMap { displayScales.indices.contains($0) ? displayScales[$0] : nil } ?? 1
        drawScale += (target - drawScale) * min(1, CGFloat(dt) * 5)
        if abs(drawScale - target) < 0.002 { drawScale = target }
        if backend.node.xScale != drawScale { backend.node.setScale(drawScale) }
    }

    func start() {
        world.refresh()
        worldTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshWorld() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshWorld() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        recorder.listen()
        recorder.onReplay = { [weak self] in self?.replay($0) }
        spaces = Spaces.current()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.spaceChanged() }
        calls.start()
        setRate(30)
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = true
            self?.updatePaused()
        }
        distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = false
            self?.updatePaused()
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = true
            self?.updatePaused()
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = false
            self?.updatePaused()
        }
    }

    /// Stays paused until the screen is both unlocked and awake.
    private func updatePaused() {
        setPaused(screenLocked || screensAsleep)
    }

    func setPaused(_ paused: Bool) {
        guard paused != self.paused else { return }
        self.paused = paused
        needs.isAway = paused      // it rests while nobody can see it
        overlays.setPaused(paused)
        if paused {
            timer?.invalidate()
            timer = nil
            timerFPS = 0
        } else {
            lastTick = CACurrentMediaTime()
            setRate(30)
        }
    }

    private func setRate(_ fps: Int) {
        // Which displays are busy changes as the pet moves, so the overlays are told every time.
        overlays.setFPS(fps, everywhere: ball != nil || debug.enabled || body.mode == .held)
        guard fps != timerFPS else { return }
        timerFPS = fps
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The Dock can change the visible area without changing a screen's physical frame.
    private func refreshScreenBounds() {
        let frames = NSScreen.screens.map(\.visibleFrame)
        guard frames != world.screens else { return }
        if peek != nil { endPeek(reason: "screens changed") }
        world.setScreens(frames, fullFrames: NSScreen.screens.map(\.frame))
        displayScales = Self.physicalScales()
        updateHome()
        ball?.setArea(ballArea)
    }

    private func clampBody() {
        let grip = body.cling.map { backend.bounds(for: $0.animState) }
        if body.keepOnScreen(world, gripBounds: grip) == .startedFalling { fell() }
    }

    func refreshWorld() {
        refreshScreenBounds()
        let update = world.refresh()
        if body.mode == .clinging {
            if body.followCling(world) == .startedFalling { fell() }
        } else if body.apply(update) == .startedFalling {
            fell()
        }
        clampBody()
        sounds.muted = calls.inCall
        idleSeconds = userIdleSeconds
        fullScreen = isFullScreen(frontWindow: world.windows.first?.frame, screenFrames: NSScreen.screens.map(\.frame))
    }

    func screensChanged() {
        if overlays.overlays.map(\.frame) != NSScreen.screens.map(\.frame) {
            overlays.rebuild()
            overlays.setPaused(paused)
            if timerFPS > 0 { overlays.setFPS(timerFPS, everywhere: true) }
        }
        refreshScreenBounds()
        clampBody()
        overlays.place(globalFeet: body.position)
        overlays.mirror(backend.spriteNode, globalFeet: body.position, scale: drawScale)
    }

    /// Switched to another Space (a three-finger swipe, Ctrl-arrow, Mission Control). The overlay is on every Space,
    /// so instead of just being there it runs in from the side the old Space slid off to.
    private func spaceChanged() {
        let before = spaces
        spaces = Spaces.current()
        defer { refreshWorld() }
        guard let i = world.display(at: body.position), NSScreen.screens.indices.contains(i),
              let floor = world.ground(of: i) else { return }
        let key = Spaces.key(of: NSScreen.screens[i], in: spaces)
        let step = key.flatMap { k in before[k].flatMap { b in spaces[k].map { $0 - b } } }
        let busy: Set<Behavior> = [.eat, .drink, .bath, .greet, .dangle, .fall, .cling, .peek, .chaseMe, .askCare, .ballChase]
        guard !paused, !dragging, pressPoint == nil, peek == nil, ball == nil, body.mode == .grounded,
              !brain.current.countsAsSleep, !busy.contains(brain.current) else { return }
        let b = backend.bounds(for: .run)
        guard let plan = SpaceArrival.plan(step: step, screen: world.screens[i], floor: floor, feetX: body.position.x,
                                           reach: max(abs(b.minX), abs(b.maxX)) * targetScale(on: i) + 8,
                                           depth: .random(in: 0.2...0.45)) else { return }
        TransitionLog.append("space switch (step \(step.map(String.init) ?? "?")): run in from the "
            + (plan.fromLeft ? "left" : "right") + " on screen \(i) to x=\(Int(plan.stopX))")
        brain.interrupt(with: .arrive, duration: .infinity)
        beginBehavior(.arrive)
        executor.arriveX = plan.stopX
        enteringScreen = i
        body.startEntering(onto: floor, from: plan.startX)
    }

    /// A one-off line that isn't about its needs, like a new version being out. Quiet while hiding at an edge.
    func announce(_ text: String) {
        _ = say(SpeechLibrary.Line(text: text, bubble: .speech, icon: "sparkles"))
    }

    /// Debug (SIGUSR2): "peek" puts it down at an outer screen edge, "cross" walks it over to the next display,
    /// "check" checks for updates without the dialog, anything else is a care visit.
    private func replay(_ what: String) {
        switch what {
        case "peek": replayPeek()
        case "cross": replayCross()
        case "check": onCheckForUpdates?()
        default: replayCareVisit()
        }
    }

    /// Picks it up and lets it go by an outer edge of its display (not one another display carries on from), just
    /// above the floor, as a drag would.
    private func replayPeek() {
        guard body.mode != .held, let i = world.display(at: body.position), let floor = world.ground(of: i) else { return }
        if peek != nil { endPeek(reason: "replay") }
        mind.wake()
        let screen = world.screens[i]
        body.pickUp()
        var spot = CGPoint(x: screen.minX + 30, y: floor.y + 4)
        body.moveHeld(to: spot)
        if edgePeekSpot() == nil {
            spot.x = screen.maxX - 30
            body.moveHeld(to: spot)
        }
        dragging = true
        pressPoint = spot
        mouseUp(at: spot)
    }

    /// Walks over to the floor of the display next door, across the seam.
    private func replayCross() {
        guard body.mode == .grounded, peek == nil, let here = world.display(at: body.position),
              let floor = world.screens.indices.filter({ $0 != here }).compactMap({ world.ground(of: $0) })
                .min(by: { abs($0.clampX(body.position.x) - body.position.x) < abs($1.clampX(body.position.x) - body.position.x) })
        else { return }
        mind.wake()
        stayUntil = 0
        brain.interrupt(with: .walk, duration: 30)
        beginBehavior(.walk)
        executor.targetX = floor.clampX(body.position.x) + (floor.minX > body.position.x ? 260 : -260)
    }

    /// Comes over to the cursor asking for food and, a moment later, gets it, as if clicked.
    private func replayCareVisit() {
        guard peek == nil, body.mode != .held else { return }
        mind.wake()
        perform(mind.visit(for: .hunger))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.pet() }
    }

    /// How far below its feet the floor it would land on is, in the pet's own (unscaled) points. Nil when there's
    /// nothing under it to cast a shadow on, or it's holding on to an edge.
    private var shadowDrop: CGFloat? {
        switch body.mode {
        case .clinging, .peeking: return nil
        case .grounded, .entering: return 0
        case .airborne, .roaming, .held:
            let p = body.position
            guard let floor = world.segments.filter({ $0.contains(x: p.x) && $0.y <= p.y + 1 }).max(by: { $0.y < $1.y }),
                  world.display(at: CGPoint(x: p.x, y: floor.y + 1)) == world.display(at: p) else { return nil }
            return max(0, p.y - floor.y) / max(drawScale, 0.01)
        }
    }

    /// Called when the floor disappears under the corgi.
    func fell() {
        TransitionLog.append("fell at \(Int(body.position.x)),\(Int(body.position.y)) during \(brain.current.rawValue)")
        Effects.floatDoodle("exclamation", fallback: "❗", on: backend.node, height: backend.size.height)
        brain.interrupt(with: .fall, duration: 5)
        beginBehavior(.fall)
    }

    func beginBehavior(_ b: Behavior) {
        playback.cancelReaction()
        if b.countsAsSleep && !needs.state.isAsleep { sounds.play(.snore) }
        // Ignored: a little tear, then back to what it was doing. It leaves you alone for longer after each time.
        ignoredFloat = mind.began(b)
        if ignoredFloat { Effects.floatDoodle("teardrop", fallback: "💧", on: backend.node, height: backend.size.height) }
        if b == .askCare {
            visitLine = nil
            lastVisitBubble = nil
        }
        if b != .peek && peek != nil { endPeek(reason: "now \(b.rawValue)") }
        if body.mode == .clinging && b != .cling && b != .dangle {
            body.letGo()
            sounds.play(.letGo)
            playback.requestReaction(.letGo, mode: body.mode)
        }
        if b != .ballChase { endBall() }
        if chaseMe && b != .chaseMe && b != .dangle { chaseMe = false }
        // Reactions play at once when they're needed, so their art is loaded ahead.
        if b == .dangle || b == .fall { backend.prepare([.state(.land)]) }
        if b.countsAsSleep { backend.prepare([.state(.wiggle)]) }
        if b == .yawn { sounds.play(.yawn) }
        if b == .eat { sounds.play(.eat) }
        if b == .drink {
            sounds.play(.drink)
            saidRefreshed = false
        }
        if b == .bath { sounds.play(.bath) }
        if b == .sit && brain.catchingBreath {
            Effects.floatDoodle("sweat-drops", fallback: "💦", on: backend.node, height: backend.size.height * 0.9)
        }
        executor.speedScale = needs.isLow(.happiness) ? 0.6 : 1
        let wasRoaming = body.mode == .roaming
        executor.begin(b, body: body, world: world, cursor: NSEvent.mouseLocation)
        // Fed, watered, bathed or tucked in while up by the cursor: hearts on the way down.
        if wasRoaming && body.isFloatingDown && [.eat, .drink, .bath, .sleep].contains(b) {
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 3)
        }
        if b == .ballChase { spawnBall() }
    }

    /// The executor says the current behavior is done.
    func stepFinished() {
        if brain.current == .ballChase && executor.carryingBall {
            brain.interrupt(with: .playBallHome, duration: Double.random(in: 8...15))
            beginBehavior(.playBallHome)
            return
        }
        brain.finishCurrent()
    }

    func feed() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .eat, duration: Self.eatSeconds)
        beginBehavior(.eat)
        needs.feed()
        Effects.floatDoodle("menu:feed", fallback: "🍖", on: backend.node, height: backend.size.height)
    }

    static let eatSeconds = 4.0
    static let drinkSeconds = 4.0
    static let refreshedSeconds = 2.0

    /// How far through the meal it is, counted from when the eating or drinking loop first shows
    /// (getting down to the bowl doesn't use up the full bowl).
    private func mealProgress(for base: AnimState) -> Double {
        let now = CACurrentMediaTime()
        if mealStart == nil {
            guard playback.transitionTarget == nil, playback.currentState?.base == base else { return 0 }
            mealStart = now
            mealEnd = now + max(0.5, base == .drink ? brain.remaining - Self.refreshedSeconds : brain.remaining)
        }
        guard let start = mealStart else { return 0 }
        return min(1, (now - start) / (mealEnd - start))
    }

    /// Full, half or empty bowl as the meal goes on (0 at the start, 1 when done).
    private static func bowl(_ base: AnimState, progress: Double) -> AnimState {
        let half: AnimState = base == .eat ? .eatHalf : .drinkHalf
        let empty: AnimState = base == .eat ? .eatEmpty : .drinkEmpty
        return progress < 0.35 ? base : progress < 0.7 ? half : empty
    }

    /// A few laps from the water bowl, then a happy "ahh".
    func drink() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .drink, duration: Self.drinkSeconds + Self.refreshedSeconds)
        beginBehavior(.drink)
        needs.drink()
        // The drinking frames are subtle at desktop size, so keep the laps audible the whole time.
        for k in 1...2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3 * Double(k)) { [weak self] in
                guard let self, self.brain.current == .drink else { return }
                self.sounds.play(.drink)
            }
        }
        Effects.floatDoodle("water-droplet", fallback: "💧", on: backend.node, height: backend.size.height, count: 3)
    }

    func bath() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .bath, duration: 4)
        beginBehavior(.bath)
        needs.bath()
        Effects.floatDoodle("sparkles", fallback: "🫧", on: backend.node, height: backend.size.height, count: 5)
    }

    func nap() {
        mind.gotAttention()
        brain.interrupt(with: .sleep, duration: 120)
        beginBehavior(.sleep)
    }

    /// Throws a ball that flies around the screen. The corgi chases it, carries it home, and plays.
    func playBall() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .ballChase, duration: 30)
        beginBehavior(.ballChase)
    }

    /// Menu toggle. On: fly after the cursor and wait beside it. Off: fall to the floor and go home.
    func setChaseMe(_ on: Bool) {
        guard on != chaseMe else { return }
        mind.gotAttention()
        if on {
            mind.wake()
            brain.interrupt(with: .chaseMe, duration: .infinity)
            beginBehavior(.chaseMe)
            chaseMe = true
        } else {
            chaseMe = false
            brain.interrupt(with: .goHome, duration: 30)
            beginBehavior(.goHome)
        }
    }

    private var ballArea: [CGRect] {
        Ball.area(for: world.screens, reachableFrom: world.roamingScreens(headroom: body.config.roamHeadroom))
    }

    private func spawnBall() {
        endBall()
        let b = Ball(start: CGPoint(x: body.position.x, y: body.position.y + 60), screens: world.screens)
        b.setArea(ballArea)
        ball = b
        sounds.play(.ballBounce)
        let node = Effects.makeBall()
        ballNode = node
        overlays.place(node, global: b.position)
        executor.ballPosition = b.position
        mind.boredom.playedAlone()
    }

    /// The executor reached the ball: +25 happiness and the ball moves to the corgi's mouth.
    private func ballCaught() {
        needs.play()
        sounds.play(.ballCatch)
        Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 3)
        ball = nil
        executor.ballPosition = nil
        if let node = ballNode {
            node.removeFromParent()
            node.position = carryPoint
            node.zPosition = 20
            backend.node.addChild(node)
        }
    }

    private var carryPoint: CGPoint {
        let m = backend.mouthPoint
        return CGPoint(x: body.facingRight ? m.x : -m.x, y: m.y)
    }

    private func stepBall(dt: TimeInterval) {
        guard let b = ball else { return }
        b.step(dt: dt)
        if b.popped {
            sounds.play(.ballPop)
            if let node = ballNode, let scene = node.parent {
                let pop: SKNode = Doodles.texture("starburst").map { SKSpriteNode(texture: $0, size: CGSize(width: 30, height: 30)) }
                    ?? { let l = SKLabelNode(text: "💥"); l.fontSize = 22; return l }()
                pop.position = node.position
                scene.addChild(pop)
                pop.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
            }
            endBall()
            return
        }
        executor.ballPosition = b.position
        if let node = ballNode { overlays.place(node, global: b.position) }
    }

    private func endBall() {
        ballNode?.removeFromParent()
        ballNode = nil
        ball = nil
        executor.ballPosition = nil
    }

    /// Seconds since any keyboard or mouse event. Needs no permission.
    private var userIdleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func updateHover(dt: TimeInterval, cursor: CGPoint) {
        let blocked = dragging || pressPoint != nil || (body.mode != .grounded && body.mode != .clinging && body.mode != .peeking)
            || brain.current.countsAsSleep || brain.current == .yawn
            || CACurrentMediaTime() - lastClickPet < hover.repeatEvery
        let hovering = hitRect.contains(cursor)
        if hovering && !blocked { backend.prepare([.state(.happy), .state(.wiggle)]) }
        if hover.update(dt: dt, hovering: hovering, blocked: blocked) { hoverPet() }
    }

    private func hoverPet() {
        // Hiding behind a screen edge: no hearts, wiggles or sounds.
        if peek != nil { return }
        mind.gotAttention()
        if needs.pet() {
            sounds.play(petSound)
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 2)
            playback.requestReaction(.happy, mode: body.mode)
        }
    }

    func tick() {
        let now = CACurrentMediaTime()
        let gap = now - lastTick
        let dt = min(gap, 0.1)
        lastTick = now
        // A tick that came late is a visible hitch (decoding an animation's frames, say).
        if timerFPS > 0, gap > 2.5 / Double(timerFPS), gap < 5 {
            TransitionLog.append("slow tick \(Int(gap * 1000))ms at \(timerFPS)fps state=\(playback.currentState?.rawValue ?? "nil") "
                + "target=\(playback.transitionTarget?.rawValue ?? "-") behavior=\(brain.current.rawValue)")
        }
        refreshScreenBounds()
        clampBody()
        playback.advance(dt: dt, mode: body.mode)

        let cursor = NSEvent.mouseLocation
        home.observe(body.position)
        executor.leash = now < stayUntil ? (center: stayX, radius: 300) : nil
        for event in mind.update(dt: dt, senses(at: now)) { perform(event) }
        updateHover(dt: dt, cursor: cursor)
        updateVisit(now: now)
        stepBall(dt: dt)
        if playback.holdsGroundedMotion(in: body.mode) {
            body.stop()
            body.hover()
        } else if executor.step(brain.current, body: body, world: world, cursor: cursor) {
            stepFinished()
        }
        // Even a planted reaction must notice a vanished floor and start falling immediately.
        wasFloatingDown = body.isFloatingDown
        if let event = body.step(dt: dt, world: world) {
            if executor.handle(event, behavior: brain.current, body: body) { stepFinished() }
            if event == .landed {
                // Landing after being dropped: that's the spot to stay around.
                if now < stayUntil && stayUntil - now > Self.stayPutSeconds - 6 { stayX = body.position.x }
                // Floating down ends in a soft landing: no thud and no winded landing pose.
                if !wasFloatingDown {
                    sounds.play(.land)
                    playback.requestReaction(.land, mode: body.mode)
                }
                if brain.current == .fall { brain.finishCurrent() }
            }
            if event == .startedFalling { fell() }
        }
        if enteringScreen != nil && body.mode != .entering {
            enteringScreen = nil
            // Something else started while it ran in (fed, say): it stops once it's on the floor.
            if brain.current != .arrive { body.stop() }
        }
        updatePeek(dt: dt)
        clampBody()
        updateMovementSounds(dt: dt)
        updateDrawScale(dt: dt)
        checkSpriteSize()
        let effort: Exertion = body.isRunning || (body.isMoving && brain.current.exertion == .hard) ? .hard
            : body.isMoving ? .light : .rest
        needs.exert(effort, seconds: dt)
        if effort == .hard { mind.ran() }

        // The pose first, then where it's drawn: the copy on a neighbouring display is made from the sprite as it
        // is now, so a change of animation shows on both displays in the same frame.
        updateAnimation()
        // Cling sprites are drawn for their side already, so they are never mirrored.
        backend.setFacing(right: body.mode == .clinging ? true : body.facingRight,
                          animated: body.mode == .grounded || body.mode == .roaming)
        backend.setShadow(drop: shadowDrop)
        if let i = enteringScreen {
            // Still past the edge: drawn only on its own display, which hides the part not in yet.
            overlays.place(globalFeet: body.position, screen: i)
            overlays.hideMirrors()
        } else {
            overlays.place(globalFeet: body.position)
            overlays.mirror(backend.spriteNode, globalFeet: body.position, scale: drawScale)
        }
        if brain.current.countsAsSleep && now - lastZzz > 2 {
            lastZzz = now
            snoreTick.toggle()
            if snoreTick { sounds.play(.snore) }   // every other Zzz, about every 4s
            Effects.floatDoodle("zzz", fallback: "💤", on: backend.node, height: backend.size.height * 0.8)
        }
        if body.mode == .held && now - lastSweat > 0.6 {
            lastSweat = now
            Effects.floatDoodle("sweat-drops", fallback: "💦", on: backend.node, height: backend.size.height * 0.9)
        }
        if executor.carryingBall, let n = ballNode, n.parent === backend.node {
            n.position = carryPoint
            n.isHidden = true   // the holdBall sprite already has the ball in its mouth
        }
        recorder.capture(node: backend.node, mirror: overlays.visibleMirror, global: body.position,
                         info: "\(playback.currentState?.rawValue ?? "nil")\t\(playback.transitionTarget?.rawValue ?? "-")\t"
                             + "\(brain.current.rawValue)\t\(body.mode)\t\(body.facingRight ? "R" : "L")\t\(timerFPS)"
                             + "\t\(String(format: "%.1f", hitRect.minX))\t\(String(format: "%.1f", hitRect.maxX))"
                             + "\t\(String(format: "%.1f,%.1f", hitRect.minY, hitRect.maxY))\t\(String(format: "%.3f", drawScale))"
                             + "\t\(overlays.debugState())")
        debug.update(world: world, hitRect: hitRect, behavior: brain.current, overlays: overlays)
        let overBubble = visibleBubble()?.rect.contains(cursor) ?? false
        overlays.setClickThrough(!(body.mode == .held || hitRect.contains(cursor) || overBubble))
        // The art plays at about 24 fps, so the screen never drops below 30; moving gets 60 so it glides.
        setRate(body.isMoving || body.mode == .held || ball != nil ? 60 : 30)
    }

    private func senses(at now: CFTimeInterval) -> PetMind.Senses {
        var s = PetMind.Senses()
        s.idleSeconds = idleSeconds
        s.fullScreen = fullScreen
        s.inCall = calls.inCall
        s.mode = body.mode
        s.hiding = peek != nil
        s.inHand = dragging || pressPoint != nil
        s.chasingYou = chaseMe
        s.ballInPlay = ball != nil
        s.midMove = playback.holdsGroundedMotion(in: body.mode)
        s.atHome = home.isHome(body.position)
        s.secondsAwayFromHome = home.secondsAway
        s.canHop = !world.reachableSegments(from: body.position, maxJumpUp: body.config.maxJumpUp,
                                            maxJumpAcross: body.config.maxJumpAcross).isEmpty
        s.stayPut = now < stayUntil
        return s
    }

    private func perform(_ event: PetMind.Event) {
        switch event {
        case .begin(let b): beginBehavior(b)
        case .wokeUp: playback.requestReaction(.wiggle, mode: body.mode)
        case .hint(let need): ask(for: need, nextLine(askingFor: need))
        case .say(let mood): say(mood: mood)
        case .moment(let moment): celebrate(moment)
        }
    }

    private func celebrate(_ moment: Moment) {
        let hearts = { [backend] (count: Int) in
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: count)
        }
        switch moment {
        case .welcome(let mood):
            sounds.play(.happy)
            say(mood: mood)
        case .glance:
            playback.requestReaction(.wiggle, mode: body.mode)
            hearts(1)
        case .daysTogether(let days):
            // It has just said hello, so this comes after.
            say(SpeechLibrary.Line(text: Moments.text(days: days), bubble: .speech, icon: "hearts"), delay: 4.6)
            hearts(3)
        case .level(let level):
            sounds.play(.happy)
            playback.requestReaction(.happy, mode: body.mode)
            say(SpeechLibrary.Line(text: Moments.text(level: level), bubble: .speech, icon: "sparkles"))
            hearts(3)
        }
    }

    private func nextLine(askingFor need: Need) -> SpeechLibrary.Line? {
        sadVariant += 1
        return speech?.line(for: SpeechLibrary.category(for: need, variant: sadVariant), pet: character)
    }

    /// A bubble asking for `need`: in words, or just a picture of it when there are none.
    private func ask(for need: Need, _ line: SpeechLibrary.Line?) {
        guard peek == nil else { return }
        if let line {
            say(line, need: need)
        } else {
            Effects.thought(icon: Self.icon(for: need), fallback: need.emoji, on: backend.node, height: backend.bubbleHeight)
            tagNewestBubble(need: need)
        }
    }

    private static func icon(for need: Need) -> String {
        switch need {
        case .hunger: return "menu:feed"
        case .happiness: return "heart"
        case .energy: return "moon"
        case .cleanliness: return "sparkles"
        case .thirst: return "water-droplet"
        }
    }

    /// It came over to your cursor to ask for something: once it's there it says what, and keeps saying it.
    private func updateVisit(now: CFTimeInterval) {
        guard brain.current == .askCare, let need = mind.askingFor, !body.isMoving, now - (lastVisitBubble ?? -10) > 3.2 else { return }
        if lastVisitBubble == nil {
            sounds.play(petSound)
            visitLine = nextLine(askingFor: need)
        }
        lastVisitBubble = now
        ask(for: need, visitLine)
    }

    /// You answered: it gets what it asked for and says thanks.
    private func give(_ need: Need) {
        fulfill(need)
        say(mood: SpeechLibrary.thanks(for: need), delay: 1.2)
    }

    private func fulfill(_ need: Need) {
        switch need {
        case .hunger: feed()
        case .cleanliness: bath()
        case .happiness: playBall()
        case .energy: nap()
        case .thirst: drink()
        }
    }

    /// Paw patter while walking or running, and a boing when it jumps.
    private func updateMovementSounds(dt: TimeInterval) {
        let grounded = body.mode == .grounded
        if wasGrounded && body.mode == .airborne && body.velocity.dy > 0 { sounds.play(.hop) }
        wasGrounded = grounded
        guard grounded && body.isMoving else { stepElapsed = 0; return }
        stepElapsed += dt
        if stepElapsed >= (body.isRunning ? 0.16 : 0.3) {
            stepElapsed = 0
            sounds.play(.step)
        }
    }

    /// The bubble opens toward the middle of the screen, with its tail pointing back at the pet.
    private var tailRight: Bool {
        guard let i = world.screenIndex(containing: body.position) else { return false }
        return body.position.x > world.screens[i].midX
    }

    /// Shows `line`. A bubble asking for `need` can be clicked to give the pet that.
    @discardableResult
    private func say(_ line: SpeechLibrary.Line, delay: TimeInterval = 0, need: Need? = nil) -> Bool {
        if peek != nil { return false }                // quiet while hiding behind a screen edge
        lastLine = CACurrentMediaTime()
        Effects.say(line.text, icon: line.icon, tailRight: tailRight, on: backend.node, height: backend.bubbleHeight, delay: delay)
        tagNewestBubble(need: need)
        return true
    }

    /// A line from the given mood, if the bundled messages have one.
    @discardableResult
    private func say(mood: String, delay: TimeInterval = 0) -> Bool {
        guard let line = speech?.line(for: mood, pet: character) else { return false }
        return say(line, delay: delay, need: SpeechLibrary.need(forCategory: mood))
    }

    /// Remembers what the bubble just added asks for, so clicking it can give the pet that.
    private func tagNewestBubble(need: Need?) {
        guard let bubble = backend.node.children.last(where: { $0.name == "bubble" }) else { return }
        bubble.userData = NSMutableDictionary(dictionary: ["need": need?.rawValue ?? ""])
    }

    /// The bubble showing right now and where it is on screen, with the need it asks about (nil: just chatting).
    private func visibleBubble() -> (node: SKNode, rect: CGRect, need: Need?)? {
        guard let b = backend.node.children.last(where: { $0.name == "bubble" && $0.alpha > 0.3 }) else { return nil }
        let f = b.calculateAccumulatedFrame(), s = drawScale
        let rect = CGRect(x: body.position.x + f.minX * s, y: body.position.y + f.minY * s,
                          width: f.width * s, height: f.height * s).insetBy(dx: -4, dy: -4)
        return (b, rect, (b.userData?["need"] as? String).flatMap(Need.init(rawValue:)))
    }

    /// Clicked a bubble: give the pet what it asked for, or just pet it for a chatty one.
    private func tapBubble(_ b: (node: SKNode, rect: CGRect, need: Need?)) {
        b.node.name = nil
        b.node.removeAllActions()
        b.node.run(.sequence([.fadeOut(withDuration: 0.12), .removeFromParent()]))
        guard let need = b.need else {
            pet()
            return
        }
        mind.gotAttention()
        if mind.askingFor == need { _ = mind.answer() }
        give(need)
    }

    func applyProfile(_ profile: PetProfile) {
        character = profile.character
        mind.asksForCare = profile.askForCare
        sounds.enabled = profile.soundsOn
        petSound = profile.character == .sheep ? .petSheep : .petCorgi
    }

    // MARK: Hiding behind a screen edge

    /// The draw scale the pet will have on display `i` (it eases there; see `updateDrawScale`).
    private func targetScale(on i: Int) -> CGFloat {
        displayScales.indices.contains(i) ? displayScales[i] : 1
    }

    /// Where to hide if it was just let go next to a display's outer left or right edge, when the pack has the art.
    private func edgePeekSpot() -> EdgePeek? {
        let bounds = backend.bounds(for: .peekEdge)
        let scale = world.display(at: body.position).map(targetScale(on:)) ?? drawScale
        guard let spot = EdgePeekFinder.find(feet: body.position, screens: world.screens, seams: world.seams,
                                             floors: world.segments, bounds: bounds, scale: scale),
              backend.available.contains(spot.animState) else { return nil }
        return spot
    }

    private func startPeek(_ spot: EdgePeek) {
        mind.putAway()
        peek = EdgePeekSession(spot: spot, stay: .random(in: EdgePeekSession.stay))
        let scale = targetScale(on: spot.screen)
        executor.peekStandX = spot.standX(bounds: backend.bounds(for: spot.animState), scale: scale)
        brain.interrupt(with: .peek, duration: .infinity)
        beginBehavior(.peek)
        // Put down at the edge: go straight behind the edge, with no fall, landing, walk or glide to watch.
        peek?.arrived()
        hide(spot, snap: true)
        TransitionLog.append("peek \(spot.kind.rawValue) \(spot.side.rawValue) edge x=\(Int(spot.edgeX)) y=\(Int(spot.y)) "
            + "screen \(spot.screen) from \(Int(body.position.x)),\(Int(body.position.y)) for \(Int(peek!.remaining))s")
        if spot.kind == .hold { hide(spot) }
    }

    /// Goes behind the edge: no gravity, feet on the spot that puts the art's edge column on the screen edge.
    private func hide(_ spot: EdgePeek, snap: Bool = false) {
        body.startPeeking(at: spot.feet(bounds: backend.bounds(for: spot.animState), scale: drawScale),
                          facingRight: spot.facingRight, snap: snap)
    }

    private func updatePeek(dt: TimeInterval) {
        guard var p = peek else { return }
        let spot = p.spot
        if p.update(dt: dt) {
            endPeek(reason: "didn't reach the edge")
            brain.finishCurrent()
            return
        }
        switch p.phase {
        case .approaching:
            // Walking up to the end of the floor; there it turns to face the screen and hides.
            let target = spot.standX(bounds: backend.bounds(for: spot.animState), scale: drawScale)
            executor.peekStandX = target
            guard body.mode == .grounded, playback.reactionState == nil, let x = target,
                  abs(body.position.x - x) < 1, abs(body.position.y - spot.y) <= 2 else { break }
            p.arrived()
            hide(spot)
        case .peeking, .leaving:
            guard body.mode == .peeking else {
                // Picked up or knocked off; the caller already moved on.
                peek = nil
                return
            }
            // Keep the edge column on the edge while the draw scale eases.
            body.movePeek(to: spot.feet(bounds: backend.bounds(for: spot.animState), scale: drawScale))
            if spot.kind == .floor, world.segment(under: CGPoint(x: spot.floorEnd ?? body.position.x, y: spot.y)) == nil {
                endPeek(reason: "floor went away")
                brain.finishCurrent()
                return
            }
            if p.isOut(currentState: playback.currentState, transitionTarget: playback.transitionTarget) {
                peek = nil
                comeOut(p)
                return
            }
        }
        peek = p
    }

    /// The exit art has played: back to normal, standing at the end of the floor or dropping from the hold.
    private func comeOut(_ p: EdgePeekSession) {
        TransitionLog.append("peek over (\(p.spot.kind.rawValue))")
        executor.peekStandX = nil
        if p.spot.kind == .floor, let x = p.spot.floorEnd,
           let floor = world.segment(under: CGPoint(x: x, y: p.spot.y)) {
            body.stopPeeking(onto: floor)
            brain.finishCurrent()
        } else {
            body.stopPeeking(onto: nil)
            brain.interrupt(with: .fall, duration: 5)
            beginBehavior(.fall)
        }
    }

    /// Cut short (picked up, fed, displays changed): out at once, without the exit art.
    private func endPeek(reason: String) {
        guard let p = peek else { return }
        peek = nil
        executor.peekStandX = nil
        TransitionLog.append("peek ended: \(reason)")
        guard body.mode == .peeking else { return }
        if p.spot.kind == .floor, let x = p.spot.floorEnd,
           let floor = world.segment(under: CGPoint(x: x, y: p.spot.y)) {
            body.stopPeeking(onto: floor)
        } else {
            body.stopPeeking(onto: nil)
            sounds.play(.letGo)
            playback.requestReaction(.letGo, mode: body.mode)
        }
    }

    private func updateAnimation() {
        var state = peek?.animState ?? body.cling?.animState
            ?? animState(for: brain.current, mode: body.mode, isMoving: body.isMoving,
                         isRunning: body.isRunning, carrying: executor.carryingBall)
        if (body.mode == .grounded || body.mode == .roaming), brain.current == .askCare && !body.isMoving {
            state = mind.askingFor == .thirst ? .thirsty : .beg   // asking nicely
        }
        // Coming down after floating by the cursor is something it does, not a fall: no flailing.
        if body.isFloatingDown { state = ignoredFloat ? .roam : .happy }
        if body.mode == .grounded && brain.current == .beg && needs.state.thirst < needs.state.hunger { state = .thirsty }
        // The last two seconds of a drink are the happy "ahh".
        if (state == .eat && brain.current == .eat) || (state == .drink && brain.remaining >= Self.refreshedSeconds) {
            state = Self.bowl(state, progress: mealProgress(for: state))
        } else {
            mealStart = nil
        }
        if state.base == .drink && brain.remaining < Self.refreshedSeconds {
            state = .refreshed
            if !saidRefreshed {
                saidRefreshed = true
                say(mood: "refreshed")
            }
        }
        // A bridge holds the pet still, which would otherwise read as "stopped" and retarget it (run -> sit -> run ...).
        // Keep heading where it was going unless the behavior itself changed.
        if let target = playback.transitionTarget, playback.holdsGroundedMotion(in: body.mode),
           brain.current == transitionBehavior {
            state = target
        }
        if playback.transitionTarget == nil { transitionBehavior = brain.current }
        playback.update(state, mode: body.mode)
    }

}

extension PetController: SceneInputHandler {
    func mouseDown(at global: CGPoint) {
        // A click on a speech or thought bubble answers it.
        if !hitRect.contains(global), let b = visibleBubble(), b.rect.contains(global) {
            bubbleTapped = true
            tapBubble(b)
            return
        }
        // The panel takes clicks while the cursor was over the corgi last tick; a roaming corgi may have moved off.
        guard hitRect.contains(global) else {
            pressPoint = nil
            return
        }
        pressPoint = global
        pressTime = CACurrentMediaTime()
        dragging = false
    }

    func mouseDragged(to global: CGPoint) {
        guard let start = pressPoint else { return }
        // A click often comes with a little slip of the hand, more so when the pet is moving under the cursor. Only a
        // clear pull, or a smaller one after holding on for a moment, picks it up.
        let pulled = hypot(global.x - start.x, global.y - start.y)
        if !dragging && (pulled > 14 || (pulled > 6 && CACurrentMediaTime() - pressTime > 0.3)) {
            dragging = true
            mind.pickedUp()
            body.pickUp()
            sounds.play(.pickup)
            brain.interrupt(with: .dangle, duration: .infinity)
            beginBehavior(.dangle)
        }
        if dragging {
            body.moveHeld(to: CGPoint(x: global.x, y: global.y - backend.size.height * 0.8))
            refreshScreenBounds()
            clampBody()
            prepareToLetGo(at: global)
        }
    }

    /// The window edge it would hold on to if let go now: where its feet are, or where the cursor is.
    private func clingSpot(cursor: CGPoint) -> (spot: ClingSpot, contact: CGPoint)? {
        guard let spot = ClingFinder.find(body.position, windows: world.windows) ?? ClingFinder.find(cursor, windows: world.windows),
              let contact = ClingFinder.contact(spot, windows: world.windows),
              rects(placementRects(world.screens, bounds: backend.bounds(for: spot.animState)), contain: contact) else { return nil }
        return (spot, contact)
    }

    /// Loads the art for where it would end up, so letting go of it is smooth.
    private func prepareToLetGo(at cursor: CGPoint) {
        guard CACurrentMediaTime() - lastDropLook > 0.1 else { return }
        lastDropLook = CACurrentMediaTime()
        if let cling = clingSpot(cursor: cursor) {
            backend.prepare([.state(cling.spot.animState)])
        } else if let edge = edgePeekSpot() {
            backend.prepare([.bridge("enter:\(edge.animState.rawValue)"), .state(edge.animState)])
        }
    }

    func mouseUp(at global: CGPoint) {
        defer {
            pressPoint = nil
            dragging = false
        }
        if bubbleTapped {
            bubbleTapped = false
            return
        }
        if dragging {
            body.release()
            if chaseMe {
                brain.interrupt(with: .chaseMe, duration: .infinity)
                beginBehavior(.chaseMe)
            } else if let cling = clingSpot(cursor: global) {
                // Dropped near a window edge: hold on to it for a good while.
                body.startClinging(cling.spot, at: cling.contact)
                brain.interrupt(with: .cling, duration: .random(in: brain.config.durations[.cling] ?? 1800...2400))
                beginBehavior(.cling)
            } else if let spot = edgePeekSpot() {
                // Dropped by a screen edge: it hides behind it and peeks back in for a few minutes.
                stayUntil = CACurrentMediaTime() + Self.stayPutSeconds
                stayX = body.position.x
                startPeek(spot)
            } else {
                // Stay where dropped: this spot is its home for a while.
                stayUntil = CACurrentMediaTime() + Self.stayPutSeconds
                stayX = body.position.x
                brain.interrupt(with: .fall, duration: 5)
                beginBehavior(.fall)
            }
        } else if pressPoint != nil {
            pet()
        }
    }

    func rightMouseDown(_ event: NSEvent, in view: NSView) {
        onRightClick?(event, view)
    }

    func pet() {
        if peek != nil { return }
        mind.gotAttention()
        lastClickPet = CACurrentMediaTime()
        if let need = mind.answer() {
            give(need)
            return
        }
        if chaseMe {
            if needs.catchPet() {
                sounds.play(petSound)
                Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 4)
                playback.requestReaction(.happy, mode: body.mode)
            }
            return
        }
        mind.wake()
        if needs.pet() {
            sounds.play(petSound)
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 3)
            playback.requestReaction(.wiggle, mode: body.mode)
            if Int.random(in: 0..<4) == 0, CACurrentMediaTime() - lastLine >= 60 { say(mood: "happy") }
        }
    }
}
#endif
