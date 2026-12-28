#if canImport(AppKit)
import AppKit
import CorgiCore

/// Tricks: the signs you make, and how it goes.
extension PetController {
    /// The first click is a pet. Exactly one more right after it asks for its paw; go on clicking and it's just petting.
    func clicked() {
        let now = CACurrentMediaTime()
        clicks = now - lastClick < NSEvent.doubleClickInterval ? clicks + 1 : 1
        lastClick = now
        guard clicks == 2, body.mode == .grounded, !chaseMe else { return pet() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.lastClick == now, self.pressPoint == nil else { return }
            self.ask(for: .paw)
        }
    }

    func watchHand(_ cursor: CGPoint, now: CFTimeInterval) {
        guard !dragging, pressPoint == nil, peek == nil else { return }
        guard let trick = signs.feel(cursor, pet: hitRect, at: now) else { return }
        // That it has to grow into it is worth hearing once. It may not even have been meant as a sign.
        guard needs.level >= trick.level || now - tooYoungAt > 90 else { return }
        ask(for: trick)
    }

    /// You picked it in the menu. It comes out from behind the edge or off its window for it first.
    func wish(for trick: Trick) {
        comeDown()
        wished = (trick, CACurrentMediaTime() + 20)
    }

    /// As soon as it has all four on the floor, or its mouth free.
    func tryTrick(now: CFTimeInterval) {
        guard let wish = wished else { return }
        if now > wish.until {
            wished = nil
            wonder()
        } else if body.mode == .grounded, !dragging, ask(for: wish.trick, plainly: true) {
            wished = nil
        }
    }

    /// False when it's in the middle of something.
    @discardableResult
    func ask(for trick: Trick, plainly: Bool = false) -> Bool {
        guard peek == nil else { return false }
        switch mind.asked(for: trick, senses(at: CACurrentMediaTime()), plainly: plainly) {
        case .busy: return false
        case .tooYoung(let level):
            tooYoungAt = CACurrentMediaTime()
            wonder()
            say(mood: "trickLater", ["level": String(level)])
        case .tries(let event):
            TransitionLog.append("trick: \(trick.rawValue), \(mind.attempt?.works == true ? "gets it" : "muddles it")")
            trickSince = nil
            perform(event)
        }
        return true
    }

    /// Goes on to something else once the trick has been played, or after a moment of looking puzzled.
    func followTrick(now: CFTimeInterval) {
        guard brain.current == .trick, let attempt = mind.attempt, playback.currentState == attempt.pose,
              playback.transitionTarget == nil else {
            trickSince = nil
            return
        }
        let since = trickSince ?? now
        if trickSince == nil {
            trickSince = now
            if !attempt.works { wonder() }
        }
        guard backend.isPlayedOut || now - since > (attempt.works ? 6 : 2.4) else { return }
        trickSince = nil
        brain.finishCurrent()
        guard attempt.works else {
            say(mood: "trickWrong")
            return
        }
        household.did(attempt.trick, self)
        sounds.play(.happy)
        Effects.floatDoodle("sparkles", fallback: "✨", on: backend.node, height: backend.size.height, count: 3)
        if attempt.isMastered {
            say(mood: "trickLearned")
            Effects.floatDoodle("hearts", fallback: "💕", on: backend.node, height: backend.size.height, count: 3)
        } else if now - lastLine > 20 {
            say(mood: "trickDone")
        }
    }

    private func wonder() {
        Effects.floatDoodle("question", fallback: "❓", on: backend.node, height: backend.size.height)
    }
}
#endif
