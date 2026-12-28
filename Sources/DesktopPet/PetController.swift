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
    private let lookout = Lookout()
    let body: Body
    let backend: AnimationBackend
    let overlays: OverlayManager

    let playback: AnimationPlayback
    var saidRefreshed = false
    /// After you drop it somewhere it stays around that spot (x) until `stayUntil`.
    static let stayPutSeconds: CFTimeInterval = 10 * 60
    var stayUntil: CFTimeInterval = 0
    var stayX: CGFloat = 0
    /// Hiding behind a screen edge after being dropped next to it.
    var peek: EdgePeekSession?

    /// Each display's current Space, to tell which way a switch went (`Spaces`).
    private var spaces: [String: Int] = [:]
    /// The display it's running in on after a Space switch, while it's still past the edge.
    var enteringScreen: Int?

    /// Coming down after floating by the cursor it's pleased, unless it asked for something and was ignored.
    var ignoredFloat = false
    /// Whether it was floating down on the last tick, to tell a soft landing from a real one.
    private var wasFloatingDown = false
    var pressTime: CFTimeInterval = 0
    var lastDropLook: CFTimeInterval = 0
    /// Debug: runs "Check for Updates" with its answer going to the log and no dialog.
    var onCheckForUpdates: (() -> Void)?
    private let recorder = FrameRecorder()
    /// The current click started on a bubble, so its release isn't a pet.
    var bubbleTapped = false

    /// Taking a bath, from the hop in until it's out and dry (`followBath`).
    var inTub = false
    /// When the eating or drinking loop first showed, and when that meal ends.
    var mealStart: CFTimeInterval?
    var mealEnd: CFTimeInterval = 0
    private var timer: Timer?
    private var timerFPS = 0
    private var worldTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private lazy var freezeWatch = FreezeWatch.ifAskedFor()
    var onRightClick: ((NSEvent, NSView) -> Void)?
    var pressPoint: CGPoint?
    var dragging = false
    var chaseMe = false
    var ball: Ball?
    var ballNode: SKNode?
    /// The ball is in your hand.
    var holdsBall = false
    /// Your hand, while you have the pet or the ball in it.
    var hand = HandSpeed()
    var tickle = Tickle()
    /// Debug: until then a replay plays as if you were at the Mac, so it doesn't doze off halfway.
    var pretendHereUntil: CFTimeInterval = 0
    let debug = DebugOverlay()
    private var paused = false
    private var screenLocked = false
    private var screensAsleep = false
    private var nextZzz: CFTimeInterval = 0
    private var lastSweat: CFTimeInterval = 0
    let home = HomeTracker(clock: SystemClock())
    let hover = HoverPet()
    private var glance = Glance()
    let ears = SoundWatch()
    private var isListening = false
    private var fullScreen = false
    var lastClickPet: CFTimeInterval = 0
    /// What to call the sign-in it keeps an eye on. Nil when none is set up.
    var signInName: String?
    let sounds = SoundPlayer()
    var petSound: SoundPlayer.Effect = .petCorgi
    var bubbleStyle = BubbleStyle()
    private var snoreTick = false
    var stepElapsed: TimeInterval = 0
    var wasGrounded = true
    var speech: SpeechLibrary? = Resources.url("Bubbles/messages.json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? SpeechLibrary(data: $0) }
    var character: Character = .corgi
    var sadVariant = 0
    var lastLine: CFTimeInterval = -100
    /// What it says on this visit, and when it last said it.
    var visitLine: SpeechLibrary.Line?
    var lastVisitBubble: CFTimeInterval?
    /// What that was about. It can change while it's there: you signed in, say.
    var visitErrand: PetMind.Errand?

    init(needs: NeedsEngine, backend: AnimationBackend) {
        mind = PetMind(needs: needs)
        self.backend = backend
        playback = AnimationPlayback(backend: backend, graph: TransitionGraph(postures: backend.postures, bridges: backend.bridgeNames,
                                                                              direct: backend.directPairs))
        overlays = OverlayManager(corgiNode: backend.node)
        playback.trace = { TransitionLog.append($0) }
        let frames = NSScreen.screens.map(\.visibleFrame)
        world = World(provider: lookout, screens: frames, bodyBounds: backend.movementBounds)
        world.setScreens(frames, fullFrames: NSScreen.screens.map(\.frame))
        displayScales = Self.physicalScales()
        let vf = HomeTracker.cornerScreenIndex(frames).map { frames[$0] } ?? .zero
        let initial = CGPoint(x: vf.maxX - 80, y: vf.maxY - 100)
        var motion = BodyConfig()
        motion.walkEase = 12             // eases into a walk and glides to a stop instead of snapping
        motion.turnEase = 7
        motion.roamEase = 6
        body = Body(position: nearestPoint(to: initial, in: world.movementScreens), config: motion)
        overlays.input = self
        updateHome()
        executor.onBallCaught = { [weak self] in self?.ballCaught() }
        executor.onBallOffered = { [weak self] in self?.offerBall() }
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
    var displayScales: [CGFloat] = []
    /// The scale the pet is drawn at right now; eases toward the display it's on so crossing a seam doesn't pop.
    var drawScale: CGFloat = 1

    var lastSizeLog: CFTimeInterval = 0

    func start() {
        watchWorld()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.lookAround() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        recorder.listen()
        recorder.onReplay = { [weak self] in self?.replay($0) }
        lookout.desktops { [weak self] in self?.spaces = $0 }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.lookout.desktops { self?.spaceChanged(to: $0) }
        }
        ears.start()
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
        mind.isPaused = paused
        overlays.setPaused(paused)
        if paused {
            timer?.invalidate()
            timer = nil
            timerFPS = 0
            worldTimer?.invalidate()
            freezeWatch?.pause()
        } else {
            lastTick = CACurrentMediaTime()
            setRate(30)
            watchWorld()
        }
    }

    /// Looks around twice a second, starting now.
    private func watchWorld() {
        worldTimer?.invalidate()
        worldTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.lookAround() }
        lookAround()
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
    func refreshScreenBounds() {
        let frames = TransitionLog.timed("the screens") { NSScreen.screens.map(\.visibleFrame) }
        guard frames != world.screens else { return }
        if peek != nil { endPeek(reason: "screens changed") }
        world.setScreens(frames, fullFrames: NSScreen.screens.map(\.frame))
        displayScales = Self.physicalScales()
        updateHome()
        ball?.setArea(ballArea)
    }

    func clampBody() {
        let grip = body.cling.map { backend.bounds(for: $0.animState) }
        if body.keepOnScreen(world, gripBounds: grip) == .startedFalling { fell() }
    }

    private func lookAround() {
        lookout.look { [weak self] in self?.worldSeen() }
    }

    /// Takes in what the lookout saw: a window it's on may have moved or closed.
    private func worldSeen() {
        refreshScreenBounds()
        let update = world.refresh()
        if body.mode == .clinging {
            if body.followCling(world) == .startedFalling { fell() }
        } else if body.apply(update) == .startedFalling {
            fell()
        }
        clampBody()
        sounds.muted = ears.hearing.voice != .quiet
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
    private func spaceChanged(to now: [String: Int]) {
        let before = spaces
        spaces = now
        defer { lookAround() }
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
            brain.interrupt(with: .playBall, duration: Double.random(in: 8...15))
            beginBehavior(.playBall)
            return
        }
        brain.finishCurrent()
    }

    func tick() {
        let now = CACurrentMediaTime()
        let gap = now - lastTick
        let dt = min(gap, 0.1)
        lastTick = now
        freezeWatch?.tick()
        // A tick that came late is a visible hitch (decoding an animation's frames, say).
        if timerFPS > 0, gap > 2.5 / Double(timerFPS), gap < 5 {
            TransitionLog.append("slow tick \(Int(gap * 1000))ms at \(timerFPS)fps state=\(playback.currentState?.rawValue ?? "nil") "
                + "target=\(playback.transitionTarget?.rawValue ?? "-") behavior=\(brain.current.rawValue)")
        }
        refreshScreenBounds()
        clampBody()
        playback.advance(dt: dt, mode: body.mode)

        let cursor = NSEvent.mouseLocation
        letGoIfYouHave(now: now, cursor: cursor)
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
            if event == .bounced { sounds.play(.land) }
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
        followBath()
        // Cling sprites are drawn for their side already, so they are never mirrored.
        backend.setFacing(right: body.mode == .clinging ? true : body.facingRight,
                          animated: body.mode == .grounded || body.mode == .roaming, dt: dt)
        backend.setShadow(drop: shadowDrop)
        if isListening != ears.isTalking {
            isListening = ears.isTalking
            backend.listen(isListening)
        }
        if let toward = glance.watch(cursor, eyes: eyes, facingRight: body.facingRight, dt: dt) { backend.notice(toward) }
        // On its way out of a loop the legs keep their pace, so it leaves on the footfall it was going to.
        if playback.transitionTarget == nil { backend.pace = pace }
        backend.advance(dt: dt, body: body)
        if let i = enteringScreen {
            // Still past the edge: drawn only on its own display, which hides the part not in yet.
            overlays.place(globalFeet: body.position, screen: i)
            overlays.hideMirrors()
        } else {
            overlays.place(globalFeet: body.position)
            overlays.mirror(backend.spriteNode, globalFeet: body.position, scale: drawScale)
        }
        if brain.current.countsAsSleep && now > nextZzz {
            nextZzz = now + .random(in: 1.7...2.9)
            snoreTick.toggle()
            if snoreTick { sounds.play(.snore) }   // every other Zzz, about every 4s
            Effects.floatDoodle("zzz", fallback: "💤", on: backend.node, height: backend.size.height * 0.8,
                                from: backend.puffPoint)
        }
        if (body.mode == .held || mind.face == .scared) && now - lastSweat > 0.6 {
            lastSweat = now
            Effects.floatDoodle("sweat-drops", fallback: "💦", on: backend.node, height: backend.size.height * 0.9)
        }
        stepCaughtBall(dt: dt)
        recorder.capture(node: backend.node, mirror: overlays.visibleMirror, global: body.position,
                         info: "\(playback.currentState?.rawValue ?? "nil")\t\(playback.transitionTarget?.rawValue ?? "-")\t"
                             + "\(brain.current.rawValue)\t\(body.mode)\t\(body.facingRight ? "R" : "L")\t\(timerFPS)"
                             + "\t\(String(format: "%.1f", hitRect.minX))\t\(String(format: "%.1f", hitRect.maxX))"
                             + "\t\(String(format: "%.1f,%.1f", hitRect.minY, hitRect.maxY))\t\(String(format: "%.3f", drawScale))"
                             + "\t\(overlays.debugState())")
        debug.update(world: world, hitRect: hitRect, behavior: brain.current, overlays: overlays)
        let overBubble = visibleBubble()?.rect.contains(cursor) ?? false
        overlays.setClickThrough(!(body.mode == .held || hitRect.contains(cursor) || overBubble || holdsBall || isOnBall(cursor)))
        // The art plays at about 24 fps, so the screen never drops below 30; moving gets 60 so it glides.
        setRate(body.isMoving || body.mode == .held || ball != nil ? 60 : 30)
    }

    private func senses(at now: CFTimeInterval) -> PetMind.Senses {
        var s = PetMind.Senses()
        s.idleSeconds = now < pretendHereUntil ? 0 : lookout.latest.idleSeconds
        s.fullScreen = fullScreen
        s.inCall = ears.inCall
        s.talking = ears.isTalking
        s.musicOn = ears.hearing.musicOn
        s.mode = body.mode
        s.hiding = peek != nil
        s.inHand = dragging || pressPoint != nil || holdsBall
        s.chasingYou = chaseMe
        s.ballInPlay = ball != nil
        s.midMove = playback.holdsGroundedMotion(in: body.mode)
        s.atHome = home.isHome(body.position)
        s.secondsAwayFromHome = home.secondsAway
        s.canHop = !world.reachableSegments(from: body.position, maxJumpUp: body.config.maxJumpUp,
                                            maxJumpAcross: body.config.maxJumpAcross).isEmpty
        s.onItsWay = brain.current == .askCare && !executor.isVisiting
        s.stayPut = now < stayUntil
        return s
    }

    func applyProfile(_ profile: PetProfile) {
        character = profile.character
        mind.asksForCare = profile.askForCare
        mind.remindsOfSignIn = profile.signInReminder
        sounds.enabled = profile.soundsOn
        bubbleStyle = profile.bubbles
        petSound = profile.character == .sheep ? .petSheep : .petCorgi
    }
}
#endif
