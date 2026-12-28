#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// One pet: what it senses, what its mind makes of that, and how it looks doing it.
final class PetController {
    /// Where it lives: what it shares with the other one.
    unowned let household: Household
    var overlays: OverlayManager { household.overlays }
    var ears: SoundWatch { household.ears }
    /// What it's drawn on.
    let layer: PetLayer
    /// What it feels, wants and decides. Everything here only senses for it and acts on what it says.
    let mind: PetMind
    var needs: NeedsEngine { mind.needs }
    var brain: Brain { mind.brain }
    let executor = BehaviorExecutor()
    let world: World
    let body: Body
    let backend: AnimationBackend

    let playback: AnimationPlayback
    var saidRefreshed = false
    /// After you drop it somewhere it stays around that spot (x) until `stayUntil`.
    static let stayPutSeconds: CFTimeInterval = 10 * 60
    var stayUntil: CFTimeInterval = 0
    var stayX: CGFloat = 0
    /// Hiding behind a screen edge after being dropped next to it.
    var peek: EdgePeekSession?

    /// The display it's running in on after a Space switch, while it's still past the edge.
    var enteringScreen: Int?

    /// Coming down after floating by the cursor it's pleased, unless it asked for something and was ignored.
    var ignoredFloat = false
    /// Whether it was floating down on the last tick, to tell a soft landing from a real one.
    private var wasFloatingDown = false
    var pressTime: CFTimeInterval = 0
    var lastDropLook: CFTimeInterval = 0
    /// The current click started on a bubble, so its release isn't a pet.
    var bubbleTapped = false

    /// Taking a bath, from the hop in until it's out and dry (`followBath`).
    var inTub = false
    /// When the eating or drinking loop first showed, and when that meal ends.
    var mealStart: CFTimeInterval?
    var mealEnd: CFTimeInterval = 0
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
    var signs = HandSigns()
    /// Clicks in a row, and when the last one was.
    var clicks = 0
    var lastClick: CFTimeInterval = 0
    /// When the trick it's doing first showed.
    var trickSince: CFTimeInterval?
    /// One you picked in the menu, as soon as it can and as long as you'd wait for it.
    var wished: (trick: Trick, until: CFTimeInterval)?
    /// When it last said it's too young for one.
    var tooYoungAt: CFTimeInterval = -100
    /// With the other pet (see `Duo`): how it stands there, what comes next, and whether that's the other one's TV.
    var stagePose: AnimState?
    var nextPose: AnimState?
    private(set) var sharesTV = false
    /// Debug: until then a replay plays as if you were at the Mac, so it doesn't doze off halfway.
    var pretendHereUntil: CFTimeInterval = 0
    private var nextZzz: CFTimeInterval = 0
    private var lastSweat: CFTimeInterval = 0
    let home: HomeTracker
    let hover = HoverPet()
    private var glance = Glance()
    private var isListening = false
    private var fullScreen = false
    var lastClickPet: CFTimeInterval = 0
    /// What to call the sign-in it keeps an eye on. Nil when none is set up.
    var signInName: String?
    let sounds = SoundPlayer()
    var petSound: SoundPlayer.Effect { character == .sheep ? .petSheep : .petCorgi }
    var bubbleStyle = BubbleStyle()
    private var snoreTick = false
    var stepElapsed: TimeInterval = 0
    var wasGrounded = true
    var speech: SpeechLibrary? = Resources.url("Bubbles/messages.json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? SpeechLibrary(data: $0) }
    let character: Character
    var sadVariant = 0
    var lastLine: CFTimeInterval = -100
    /// What it says on this visit, and when it last said it.
    var visitLine: SpeechLibrary.Line?
    var lastVisitBubble: CFTimeInterval?
    /// What that was about. It can change while it's there: you signed in, say.
    var visitErrand: PetMind.Errand?

    init(_ character: Character, needs: NeedsEngine, backend: AnimationBackend, in household: Household) {
        self.character = character
        self.household = household
        mind = PetMind(needs: needs)
        self.backend = backend
        playback = AnimationPlayback(backend: backend, graph: TransitionGraph(postures: backend.postures, bridges: backend.bridgeNames,
                                                                              direct: backend.directPairs))
        layer = household.overlays.add(backend.node)
        playback.trace = { TransitionLog.append($0) }
        let frames = NSScreen.screens.map(\.visibleFrame)
        world = World(provider: household.lookout, screens: frames, bodyBounds: backend.movementBounds)
        world.setScreens(frames, fullFrames: NSScreen.screens.map(\.frame))
        displayScales = Self.physicalScales()
        let vf = HomeTracker.cornerScreenIndex(frames).map { frames[$0] } ?? .zero
        home = HomeTracker(clock: SystemClock())
        // It drops in above its home. The household moves it up to the corner if that's free.
        home.isNextDoor = !household.pets.isEmpty
        let inset = home.config.insetFromRight + (home.isNextDoor ? home.config.nextDoor : 0)
        let initial = CGPoint(x: vf.maxX - inset, y: vf.maxY - 100)
        var motion = BodyConfig()
        motion.walkEase = 12             // eases into a walk and glides to a stop instead of snapping
        motion.turnEase = 7
        motion.roamEase = 6
        body = Body(position: nearestPoint(to: initial, in: world.movementScreens), config: motion)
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

    func live(nextDoor: Bool) {
        guard home.isNextDoor != nextDoor else { return }
        home.isNextDoor = nextDoor
        updateHome()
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

    /// It goes away. Nothing of it stays on the screen.
    func leave() {
        if peek != nil { endPeek(reason: "going away") }
        endBall()
        household.overlays.remove(layer)
    }

    func setPaused(_ paused: Bool) { mind.isPaused = paused }

    func setScreens(_ frames: [CGRect]) {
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

    /// Takes in what the lookout saw: a window it's on may have moved or closed.
    func worldSeen() {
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
        clampBody()
        draw()
    }

    /// Puts it where it is, with a copy on every display it reaches across onto.
    private func draw() {
        if let i = enteringScreen {
            // Still past the edge: drawn only on its own display, which hides the part not in yet.
            layer.place(globalFeet: body.position, screen: i)
            layer.hideMirrors()
        } else {
            layer.place(globalFeet: body.position)
            layer.mirror(backend.spriteNode, globalFeet: body.position, scale: drawScale)
        }
    }

    /// Switched to another Space (a three-finger swipe, Ctrl-arrow, Mission Control). The overlay is on every Space,
    /// so instead of just being there it runs in from the side the old Space slid off to.
    func spaceChanged(from before: [String: Int], to spaces: [String: Int]) {
        guard let i = world.display(at: body.position), NSScreen.screens.indices.contains(i),
              let floor = world.ground(of: i) else { return }
        let key = Spaces.key(of: NSScreen.screens[i], in: spaces)
        let step = key.flatMap { k in before[k].flatMap { b in spaces[k].map { $0 - b } } }
        let busy: Set<Behavior> = [.eat, .drink, .bath, .greet, .dangle, .fall, .cling, .peek, .chaseMe, .askCare, .ballChase]
        guard !dragging, pressPoint == nil, peek == nil, ball == nil, body.mode == .grounded,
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
        stagePose = nil
        if nextPose != nil { getSet(for: nil) }
        sharesTV = b == .watchTV && household.sharesTV(self)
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
        executor.speedScale = needs.isLow(.happiness) || mind.drowsiness.isSleepy ? 0.6 : 1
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

    /// What it's up to, for the log.
    var doing: String {
        "state=\(playback.currentState?.rawValue ?? "nil") target=\(playback.transitionTarget?.rawValue ?? "-") behavior=\(brain.current.rawValue)"
    }

    func step(dt: TimeInterval, now: CFTimeInterval, cursor: CGPoint) {
        clampBody()
        playback.advance(dt: dt, mode: body.mode)

        letGoIfYouHave(now: now, cursor: cursor)
        home.observe(body.position)
        executor.leash = now < stayUntil ? (center: stayX, radius: 300) : nil
        for event in mind.update(dt: dt, senses(at: now)) { perform(event) }
        updateHover(dt: dt, cursor: cursor)
        watchHand(cursor, now: now)
        tryTrick(now: now)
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
        followTrick(now: now)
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
        draw()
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
    }

    /// For the debug recorder.
    func debugState(fps: Int) -> String {
        "\(playback.currentState?.rawValue ?? "nil")\t\(playback.transitionTarget?.rawValue ?? "-")\t"
            + "\(brain.current.rawValue)\t\(body.mode)\t\(body.facingRight ? "R" : "L")\t\(fps)"
            + "\t\(String(format: "%.1f", hitRect.minX))\t\(String(format: "%.1f", hitRect.maxX))"
            + "\t\(String(format: "%.1f,%.1f", hitRect.minY, hitRect.maxY))\t\(String(format: "%.3f", drawScale))"
    }

    /// The cursor is on it or on something of its: a click there is for this pet.
    func wantsMouse(at p: CGPoint) -> Bool {
        body.mode == .held || holdsBall || hitRect.contains(p) || isOnBall(p) || visibleBubble()?.rect.contains(p) ?? false
    }

    /// It, or its ball, is on the move.
    var isGliding: Bool { body.isMoving || isAnywhere }
    /// It can turn up on any display from one moment to the next.
    var isAnywhere: Bool { ball != nil || body.mode == .held }

    func senses(at now: CFTimeInterval) -> PetMind.Senses {
        var s = PetMind.Senses()
        s.idleSeconds = now < pretendHereUntil ? 0 : household.lookout.latest.idleSeconds
        s.fullScreen = fullScreen
        s.inCall = ears.inCall
        s.talking = ears.isTalking
        s.musicOn = ears.hearing.musicOn
        s.battery = household.power.battery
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
        if let friend = household.friend(of: self) {
            s.friendHasYou = friend.brain.current == .askCare || friend.visibleBubble() != nil
            s.friendFocuses = friend.mind.isFocusing
        }
        return s
    }

    func applyProfile(_ profile: PetProfile) {
        mind.asksForCare = profile.askForCare
        mind.remindsOfSignIn = profile.signInReminder
        sounds.enabled = profile.soundsOn
        bubbleStyle = profile.bubbles
    }
}
#endif
