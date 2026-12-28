#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// The pets that are out and what they share: the overlays they're drawn on, the clock they live by, what's going on
/// around them on the screen, and your mouse.
final class Household: SceneInputHandler {
    let overlays = OverlayManager()
    let lookout = Lookout()
    let ears = SoundWatch()
    let power = PowerWatch()
    let debug = DebugOverlay()
    /// The first one leads: it's the one that tells you things that aren't about itself.
    private(set) var pets: [PetController] = []
    /// Debug: runs "Check for Updates" with its answer going to the log and no dialog.
    var onCheckForUpdates: (() -> Void)?
    var onRightClick: ((PetController, NSEvent, NSView) -> Void)?

    /// What two of them do together. Nil with only one out.
    private var duo: Duo?
    private var scenes: Set<Duo.Scene> = []
    /// The ball they pass each other.
    private var ballNode: SKNode?
    private var ballSize: CGSize = .zero

    private let recorder = FrameRecorder()
    private lazy var freezeWatch = FreezeWatch.ifAskedFor()
    /// Each display's current Space, to tell which way a switch went (`Spaces`).
    private var spaces: [String: Int] = [:]
    /// The pet the mouse went down on. It has the mouse until the button is up again.
    private weak var touched: PetController?
    private var timer: Timer?
    private(set) var timerFPS = 0
    private var worldTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var isPaused = false
    private var screenLocked = false
    private var screensAsleep = false

    init() { overlays.input = self }

    /// Puts that one first, if it's out.
    func lead(with pet: PetController) {
        guard let i = pets.firstIndex(where: { $0 === pet }) else { return }
        pets.insert(pets.remove(at: i), at: 0)
        for pet in pets { pet.mind.isLead = pet === pets[0] }
        if i != 0 { pairUp() }
    }

    /// Another one comes out.
    func add(_ pet: PetController) {
        pets.append(pet)
        pairUp()
        pet.setPaused(isPaused)
        pet.worldSeen()
    }

    func remove(_ pet: PetController) {
        pet.leave()
        pets.removeAll { $0 === pet }
        pairUp()
    }

    func start() {
        watchWorld()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lookAround()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        recorder.listen()
        recorder.onReplay = { [weak self] what in
            guard let self else { return }
            if what == "check" {
                self.onCheckForUpdates?()
            } else if what.hasPrefix("both "), let scene = Duo.Scene(rawValue: String(what.dropFirst(5))) {
                self.play(scene)
            } else {
                self.pets.first?.replay(what)
            }
        }
        lookout.desktops { [weak self] in self?.spaces = $0 }
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lookout.desktops { self?.spaceChanged(to: $0) }
        }
        ears.start()
        power.start()
        setRate(30)
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            distributed.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.screenLocked = locked
                self?.updatePaused()
            }
        }
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.screensAsleep = asleep
                self?.updatePaused()
            }
        }
    }

    // MARK: The clock

    /// Stays paused until the screen is both unlocked and awake.
    private func updatePaused() {
        let paused = screenLocked || screensAsleep
        guard paused != isPaused else { return }
        isPaused = paused
        pets.forEach { $0.setPaused(paused) }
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

    private func setRate(_ fps: Int) {
        // Which displays are busy changes as the pets move, so the overlays are told every time.
        overlays.setFPS(fps, everywhere: debug.enabled || pets.contains(where: \.isAnywhere))
        guard fps != timerFPS else { return }
        timerFPS = fps
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let gap = now - lastTick
        lastTick = now
        freezeWatch?.tick()
        // A tick that came late is a visible hitch (decoding an animation's frames, say).
        if timerFPS > 0, gap > 2.5 / Double(timerFPS), gap < 5 {
            TransitionLog.append("slow tick \(Int(gap * 1000))ms at \(timerFPS)fps " + pets.map(\.doing).joined(separator: ", "))
        }
        let cursor = NSEvent.mouseLocation
        refreshScreenBounds()
        direct(dt: min(gap, 0.1), now: now)
        for pet in pets { pet.step(dt: min(gap, 0.1), now: now, cursor: cursor) }
        drawBall()
        if let pet = pets.first {
            recorder.capture(node: pet.backend.node, mirror: pet.layer.visibleMirror, global: pet.body.position,
                             info: pet.debugState(fps: timerFPS) + "\t" + pet.layer.debugState())
        }
        debug.update(pets: pets, overlays: overlays)
        overlays.setClickThrough(!pets.contains { $0.wantsMouse(at: cursor) })
        // The art plays at about 24 fps, so the screen never drops below 30; moving gets 60 so it glides.
        setRate(ballNode != nil || pets.contains(where: \.isGliding) ? 60 : 30)
    }

    // MARK: The two of them

    private func pairUp() {
        if ballNode != nil { putBallAway() }
        // Nobody is left standing there, or looking at a TV that's gone.
        for pet in pets where pet.brain.current == .together || pet.sharesTV { pet.brain.finishCurrent() }
        for (i, pet) in pets.enumerated() { pet.live(nextDoor: i > 0) }
        duo = pets.count == 2 ? Duo() : nil
        scenes = pets.dropFirst().reduce(pets.first?.scenes ?? []) { $0.intersection($1.scenes) }
    }

    func friend(of pet: PetController) -> PetController? { pets.count == 2 ? pets.first { $0 !== pet } : nil }

    func sharesTV(_ pet: PetController) -> Bool {
        pets.firstIndex { $0 === pet }.flatMap { duo?.sharesTV($0) } ?? false
    }

    /// What they can do together, for the menu.
    var together: [Duo.Scene] { duo == nil ? [] : Duo.Scene.allCases.filter(scenes.contains) }

    func play(_ scene: Duo.Scene) {
        pets.forEach { $0.comeDown() }
        duo?.ask(for: scene)
    }

    func petted(_ pet: PetController) { pets.firstIndex { $0 === pet }.map { duo?.petted($0) } }

    func did(_ trick: Trick, _ pet: PetController) { pets.firstIndex { $0 === pet }.map { duo?.did(trick, $0) } }

    private func direct(dt: TimeInterval, now: CFTimeInterval) {
        guard let duo, pets.count == 2 else { return }
        var setting = Duo.Setting()
        setting.scenes = scenes
        setting.musicOn = ears.hearing.musicOn
        setting.isLively = pets.contains { $0.mind.boredom.secondsSinceInteraction < $0.brain.config.engagedFor }
        let before = duo.doing
        let cues = duo.update(dt: dt, pets.map { $0.asOne(at: now) }, setting)
        if duo.doing != before { TransitionLog.append("together: \(duo.doing)") }
        cues.forEach(follow)
    }

    private func follow(_ cue: Duo.Cue) {
        switch cue {
        case .go(let i, let x, let facingRight, let running, let pose):
            pets[i].meet(at: x, facingRight: facingRight, running: running, then: pose)
        case .pose(let i, let pose): pets[i].strike(pose)
        case .getSet(let i, let next): pets[i].getSet(for: next)
        case .begin(let i, let b, let seconds): pets[i].take(b, for: seconds)
        case .watchAlong(let i, let seconds): pets[i].take(.watchTV, for: seconds)
        case .linger(let i, let seconds): pets[i].brain.extend(to: seconds)
        case .say(let i, let mood): pets[i].say(mood: mood)
        case .hearts:
            pets.forEach { $0.heartsForTheOther() }
            pets[0].sounds.play(.happy)
        case .cheer(let i): pets[i].backend.want("hop")
        case .tagged(let i):
            pets[i].tagged()
            pets[1 - i].sounds.play(pets[1 - i].petSound)
        case .ballOut(let i): takeBallOut(of: pets[i])
        case .kicked(let i): pets[i].sounds.play(.ballBounce)
        case .ballAway: putBallAway()
        case .enjoyed(let i): pets[i].needs.hadFun()
        case .aside(let i, let x): pets[i].stepAside(to: x)
        case .trick(let i, let trick): pets[i].copy(trick)
        case .part(let i): pets[i].brain.finishCurrent()
        }
    }

    private func takeBallOut(of pet: PetController) {
        ballNode?.removeFromParent()
        ballSize = pet.backend.ball?.size ?? CGSize(width: 14, height: 14)
        ballNode = Effects.makeBall(pet.backend.ball)
        ballNode?.zPosition = 15
        pet.sounds.play(.ballBounce)
    }

    private func putBallAway() {
        guard let ballNode else { return }
        pets.first?.sounds.play(.ballPop)
        Effects.pop(ballNode)
        self.ballNode = nil
    }

    private func drawBall() {
        guard let node = ballNode, let ball = duo?.ball, let pet = pets.first else { return }
        node.setScale(pet.drawScale)
        node.zRotation = ball.angle
        overlays.place(node, global: CGPoint(x: ball.x, y: pet.body.position.y + (ballSize.height / 2 + ball.height) * pet.drawScale))
    }

    // MARK: Around them

    /// Looks around twice a second, starting now.
    private func watchWorld() {
        worldTimer?.invalidate()
        worldTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.lookAround() }
        lookAround()
    }

    private func lookAround() {
        lookout.look { [weak self] in
            guard let self else { return }
            self.refreshScreenBounds()
            self.pets.forEach { $0.worldSeen() }
        }
    }

    /// The Dock can change the visible area without changing a screen's physical frame.
    func refreshScreenBounds() {
        let frames = TransitionLog.timed("the screens") { NSScreen.screens.map(\.visibleFrame) }
        for pet in pets where pet.world.screens != frames { pet.setScreens(frames) }
    }

    private func screensChanged() {
        if overlays.overlays.map(\.frame) != NSScreen.screens.map(\.frame) {
            overlays.rebuild()
            overlays.setPaused(isPaused)
            if timerFPS > 0 { overlays.setFPS(timerFPS, everywhere: true) }
        }
        refreshScreenBounds()
        pets.forEach { $0.screensChanged() }
    }

    private func spaceChanged(to now: [String: Int]) {
        let before = spaces
        spaces = now
        if !isPaused { pets.forEach { $0.spaceChanged(from: before, to: now) } }
        lookAround()
    }

    // MARK: Your mouse

    /// The one the mouse is on, the one drawn in front first.
    private func pet(at p: CGPoint) -> PetController? { pets.reversed().first { $0.wantsMouse(at: p) } }

    func mouseDown(at global: CGPoint) {
        touched = pet(at: global)
        touched?.mouseDown(at: global)
    }

    func mouseDragged(to global: CGPoint) { touched?.mouseDragged(to: global) }

    func mouseUp(at global: CGPoint) {
        touched?.mouseUp(at: global)
        touched = nil
    }

    func rightMouseDown(_ event: NSEvent, in view: NSView) {
        guard let pet = pet(at: NSEvent.mouseLocation) ?? pets.first else { return }
        onRightClick?(pet, event, view)
    }
}
#endif
