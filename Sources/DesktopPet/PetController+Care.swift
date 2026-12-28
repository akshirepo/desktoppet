#if canImport(AppKit)
import AppKit
import CorgiCore
import SpriteKit

/// What you do for it: food, water, a bath, a nap, a game, a pet.
extension PetController {
    func feed() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .eat, duration: Self.eatSeconds)
        beginBehavior(.eat)
        needs.feed()
        Effects.floatDoodle("menu:feed", fallback: "🍖", on: backend.node, height: backend.size.height)
    }

    /// Three mouthfuls, one from each bowl: full, half, empty.
    static let eatSeconds = 9.0
    static let drinkSeconds = 6.0
    static let refreshedSeconds = 2.0

    /// How far through the meal it is, counted from when the eating or drinking loop first shows
    /// (getting down to the bowl doesn't use up the full bowl).
    func mealProgress(for base: AnimState) -> Double {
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
    static func bowl(_ base: AnimState, progress: Double) -> AnimState {
        let half: AnimState = base == .eat ? .eatHalf : .drinkHalf
        let empty: AnimState = base == .eat ? .eatEmpty : .drinkEmpty
        // The mouthful it's on is finished first, so each comes up a little early.
        return progress < 0.3 ? base : progress < 0.6 ? half : empty
    }

    /// A few laps from the water bowl, then a happy "ahh".
    func drink() {
        mind.wake()
        mind.gotAttention()
        brain.interrupt(with: .drink, duration: Self.drinkSeconds + Self.refreshedSeconds)
        beginBehavior(.drink)
        needs.drink()
        // The drinking frames are subtle at desktop size, so keep the laps audible the whole time.
        for k in 1...Int(Self.drinkSeconds / 1.3) {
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
        brain.interrupt(with: .bath, duration: Self.bathSeconds)
        beginBehavior(.bath)
        needs.bath()
    }

    /// Long enough for a few of the things it does in there.
    static let bathSeconds = 17.0

    /// A splash when it lands in the tub, and a sparkle once it's out and has shaken itself dry.
    func followBath() {
        if playback.currentState == .bath {
            guard !inTub else { return }
            inTub = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.playback.currentState == .bath else { return }
                self.sounds.play(.bath)
            }
        } else if inTub, playback.transitionTarget == nil {
            inTub = false
            guard body.mode == .grounded else { return }
            Effects.floatDoodle("sparkles", fallback: "✨", on: backend.node, height: backend.size.height, count: 5)
        }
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
        if CACurrentMediaTime() - lastLine > 12 { say(mood: "ball") }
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

    /// Menu: works alongside you for that long. On the floor with nothing to do it sits down with its book.
    func startFocus(minutes: Int) {
        mind.gotAttention()
        let settles = body.mode == .grounded && peek == nil && !chaseMe && ball == nil
        for event in mind.startFocus(Focus(minutes: minutes, from: Date()), settles: settles) { perform(event) }
        if let line = speech?.line(for: "focusStart", pet: character)?.filled(["minutes": String(minutes)]) { say(line) }
    }

    /// You answered: it gets what it asked for and says thanks.
    func give(_ need: Need) {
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

    func updateHover(dt: TimeInterval, cursor: CGPoint) {
        let blocked = dragging || pressPoint != nil || (body.mode != .grounded && body.mode != .clinging && body.mode != .peeking)
            || brain.current.countsAsSleep || brain.current == .yawn || isPerforming
            || CACurrentMediaTime() - lastClickPet < hover.repeatEvery
        let hovering = hitRect.contains(cursor) && !isOnTV(cursor)
        if hovering && !blocked { backend.prepare(playback.art(for: [.happy, .wiggle])) }
        let ticklish = hovering && !blockedForTickling && peek == nil
        if tickle.feel(cursor.x, touching: ticklish, at: CACurrentMediaTime()) {
            tickled()
        } else if hover.update(dt: dt, hovering: hovering, blocked: blocked) {
            hoverPet()
        }
    }

    /// A click that has only just petted it doesn't get in the way of this.
    private var blockedForTickling: Bool {
        dragging || pressPoint != nil || (body.mode != .grounded && body.mode != .clinging) || brain.current.countsAsSleep
            || isPerforming
    }

    /// Doing a trick, or something with the other pet. It finishes that before it wriggles about being petted.
    private var isPerforming: Bool { brain.current == .trick || brain.current == .together }

    func tickled() {
        mind.gotAttention()
        household.petted(self)
        _ = needs.pet()
        sounds.play(petSound)
        playback.requestReaction(.wiggle, mode: body.mode)
        Effects.floatDoodle("hearts", fallback: "💕", on: backend.node, height: backend.size.height, count: 4)
        if CACurrentMediaTime() - lastLine > 4 { say(mood: "tickled") }
    }

    // MARK: Its TV

    func isOnTV(_ p: CGPoint) -> Bool {
        guard let r = backend.tv else { return false }
        let s = drawScale
        return CGRect(x: body.position.x + r.minX * s, y: body.position.y + r.minY * s, width: r.width * s, height: r.height * s)
            .insetBy(dx: -4, dy: -4).contains(p)
    }

    /// You change the channel. Now and then it has something to say about that.
    func zap() {
        guard backend.tv != nil else { return }
        mind.gotAttention()
        backend.zap()
        brain.extend(to: 30)
        if CACurrentMediaTime() - lastLine > 15 { say(mood: "zap", delay: 0.5) }
    }

    private func hoverPet() {
        // Hiding behind a screen edge: no hearts, wiggles or sounds.
        if peek != nil { return }
        mind.gotAttention()
        if needs.pet() {
            household.petted(self)
            sounds.play(petSound)
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 2)
            playback.requestReaction(.happy, mode: body.mode)
        }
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
            household.petted(self)
            sounds.play(petSound)
            Effects.floatDoodle("heart", fallback: "❤️", on: backend.node, height: backend.size.height, count: 3)
            if !isPerforming { playback.requestReaction(.wiggle, mode: body.mode) }
            if Int.random(in: 0..<4) == 0, CACurrentMediaTime() - lastLine >= 60 { say(mood: "happy") }
        }
    }
}
#endif
