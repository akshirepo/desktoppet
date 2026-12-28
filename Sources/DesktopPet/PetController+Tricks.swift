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
        if let trick = signs.feel(cursor, pet: hitRect, at: now) { ask(for: trick) }
    }

    func ask(for trick: Trick) {
        guard peek == nil else { return }
        switch mind.asked(for: trick, senses(at: CACurrentMediaTime())) {
        case .busy: break
        case .tooYoung(let level):
            wonder()
            say(mood: "trickLater", ["level": String(level)])
        case .tries(let event):
            TransitionLog.append("trick: \(trick.rawValue), \(mind.attempt?.works == true ? "gets it" : "muddles it")")
            trickSince = nil
            perform(event)
        }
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
