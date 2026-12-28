#if canImport(AppKit)
import AppKit
import CorgiCore

/// Debug: acts something out on request (SIGUSR2), so it can be watched without waiting for it.
extension PetController {
    /// Debug (SIGUSR2): "peek" puts it down at an outer screen edge, "cross" walks it over to the next display,
    /// "check" checks for updates without the dialog, "ending", "ended" and "back" are the three visits about a sign-in,
    /// "focus" is the end of a focus session, "talk" is you dictating for eight seconds, "music" and "newyear" speak for
    /// themselves, anything else is a care visit.
    func replay(_ what: String) {
        switch what {
        case "peek": replayPeek()
        case "cross": replayCross()
        case "check": onCheckForUpdates?()
        case "ending": replaySignIn(.soon)
        case "ended": replaySignIn(.over)
        case "back": replaySignIn(.back)
        case "focus": replayVisit(.focusDone(minutes: 25))
        case "talk": ears.pretend(mic: true, for: 8)
        case "music": ears.pretend(music: true, for: 25)
        case "newyear": perform(.moment(.newYear(Calendar.current.component(.year, from: Date()) + 1)))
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

    private func replaySignIn(_ stage: SignInReminder.Stage) { replayVisit(.signIn(stage)) }

    private func replayVisit(_ errand: PetMind.Errand) {
        guard peek == nil, body.mode != .held else { return }
        mind.wake()
        perform(mind.visit(errand))
    }

    /// Comes over to the cursor asking for food and, a moment later, gets it, as if clicked.
    private func replayCareVisit() {
        guard peek == nil, body.mode != .held else { return }
        mind.wake()
        perform(mind.visit(.need(.hunger)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.pet() }
    }
}
#endif
