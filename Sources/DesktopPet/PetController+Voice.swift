#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// What it says and shows about how it feels, and the bubbles you can click.
extension PetController {
    /// A one-off line that isn't about its needs, like a new version being out. Quiet while hiding at an edge.
    func announce(_ text: String) {
        _ = say(SpeechLibrary.Line(text: text, bubble: .speech, icon: "sparkles"))
    }

    func perform(_ event: PetMind.Event) {
        switch event {
        case .begin(let b): beginBehavior(b)
        case .wokeUp: playback.requestReaction(.wiggle, mode: body.mode)
        case .hint(let need): ask(for: need, nextLine(askingFor: need))
        case .say(let mood): say(mood: mood)
        case .moment(let moment): celebrate(moment)
        case .tell(let errand):
            if let line = line(for: errand) { say(line) }
            if errand == .battery(.back) {
                sounds.play(.happy)
                playback.requestReaction(.happy, mode: body.mode)
                hearts(3)
            }
        }
    }

    private func hearts(_ count: Int) {
        Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: count)
    }

    private func celebrate(_ moment: Moment) {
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
            if let trick = Trick.allCases.first(where: { $0.level == level }) { say(mood: "trickNew", ["trick": trick.verb], delay: 3.2) }
        case .newYear(let year):
            sounds.play(.happy)
            if let line = speech?.line(for: "newYear", pet: character)?.filled(["year": String(year)]) { say(line, delay: 0.8) }
            Effects.fireworks(on: backend.node, height: backend.size.height, leaning: tailRight ? -1 : 1)
        }
    }

    /// It came over to your cursor for something: once it's there it says what, and keeps saying it.
    func updateVisit(now: CFTimeInterval) {
        guard brain.current == .askCare, let errand = mind.errand, executor.isVisiting else { return }
        let first = lastVisitBubble == nil || visitErrand != errand
        guard first || now - (lastVisitBubble ?? 0) > 3.2 else { return }
        lastVisitBubble = now
        visitErrand = errand
        if first { sounds.play(petSound) }
        switch errand {
        case .need(let need):
            if first { visitLine = nextLine(askingFor: need) }
            ask(for: need, visitLine)
        case .signIn, .focusDone, .battery:
            if first {
                visitLine = speech?.line(for: mood(for: errand), pet: character)
                if errand.face == .happy { hearts(3) }
            }
            if let line = line(for: errand, visitLine) { say(line) }
        }
    }

    private func mood(for errand: PetMind.Errand) -> String {
        switch errand {
        case .need(let need): return SpeechLibrary.category(for: need, variant: sadVariant)
        case .signIn(let stage): return SignInReminder.mood(for: stage)
        case .focusDone: return "focusDone"
        case .battery(let stage): return Drowsiness.mood(for: stage)
        }
    }

    /// The words for something it has to tell you, with the name and the time left filled in as they are now.
    private func line(for errand: PetMind.Errand, _ line: SpeechLibrary.Line? = nil) -> SpeechLibrary.Line? {
        var values: [String: String] = [:]
        switch errand {
        case .need: break
        case .signIn:
            guard let name = signInName, let expires = mind.signIn.expires else { return nil }
            values = ["name": name, "time": SignInReminder.words(for: expires.timeIntervalSinceNow)]
        case .focusDone(let minutes): values = ["minutes": String(minutes)]
        case .battery: values = ["percent": String(household.power.battery?.percent ?? 0)]
        }
        return (line ?? speech?.line(for: mood(for: errand), pet: character))?.filled(values)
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
            show(Bubbles.thought(icon: Self.icon(for: need), fallback: need.emoji, style: bubbleStyle), hold: 1.6, need: need)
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

    /// The bubble opens toward the middle of the screen, with its tail pointing back at the pet.
    private var tailRight: Bool {
        guard let i = world.screenIndex(containing: body.position) else { return false }
        return body.position.x > world.screens[i].midX
    }

    /// Shows `line`. A bubble asking for `need` can be clicked to give the pet that.
    @discardableResult
    func say(_ line: SpeechLibrary.Line, delay: TimeInterval = 0, need: Need? = nil) -> Bool {
        if peek != nil { return false }                // quiet while hiding behind a screen edge
        lastLine = CACurrentMediaTime()
        show(Bubbles.speech(line.text, icon: line.icon, style: bubbleStyle, tailRight: tailRight), delay: delay, need: need)
        return true
    }

    /// Remembers what the bubble asks for, so clicking it can give the pet that.
    private func show(_ bubble: SKNode, hold: TimeInterval = 2.4, delay: TimeInterval = 0, need: Need?) {
        bubble.userData = ["need": need?.rawValue ?? ""]
        Bubbles.show(bubble, on: backend.node, height: backend.bubbleHeight, hold: hold, delay: delay)
    }

    /// A line from the given mood, if the bundled messages have one.
    @discardableResult
    func say(mood: String, _ values: [String: String] = [:], delay: TimeInterval = 0) -> Bool {
        guard let line = speech?.line(for: mood, pet: character)?.filled(values) else { return false }
        return say(line, delay: delay, need: SpeechLibrary.need(forCategory: mood))
    }

    /// Takes away what it's saying and anything it was about to say.
    func hushBubbles() {
        for bubble in backend.node.children where bubble.name == Bubbles.nodeName { bubble.removeFromParent() }
    }

    /// The bubble showing right now and where it is on screen, with the need it asks about (nil: just chatting).
    func visibleBubble() -> (node: SKNode, rect: CGRect, need: Need?)? {
        guard let b = backend.node.children.last(where: { $0.name == Bubbles.nodeName && $0.alpha > 0.3 }) else { return nil }
        let f = b.calculateAccumulatedFrame(), s = drawScale
        let rect = CGRect(x: body.position.x + f.minX * s, y: body.position.y + f.minY * s,
                          width: f.width * s, height: f.height * s).insetBy(dx: -4, dy: -4)
        return (b, rect, (b.userData?["need"] as? String).flatMap(Need.init(rawValue:)))
    }

    /// Clicked a bubble: give the pet what it asked for, or just pet it for a chatty one.
    func tapBubble(_ b: (node: SKNode, rect: CGRect, need: Need?)) {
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

    /// Paw patter while walking or running, and a boing when it jumps.
    func updateMovementSounds(dt: TimeInterval) {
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
}
#endif
