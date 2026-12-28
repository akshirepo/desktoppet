#if canImport(AppKit)
import AppKit
import CorgiCore

/// Debug: acts something out on request (SIGUSR2), so it can be watched without waiting for it.
extension PetController {
    /// Debug (SIGUSR2): "peek" puts it down at an outer screen edge, "cross" walks it over to the next display,
    /// "check" checks for updates without the dialog, "ending", "ended" and "back" are the three visits about a sign-in,
    /// "tv" is a bit of television with a change of channel, "fling" throws it across the screen, "fetch" throws its ball
    /// twice, "tickle" tickles it, "paw", "spin", "roll" and "flip" ask for that trick, "focus" is the end of a focus session, "talk" is you dictating for eight seconds, "lowbattery"
    /// and "lastbattery" are a battery that needs charging and, half a minute later, is, "music" and "newyear" speak for
    /// themselves, anything else is a care visit.
    func replay(_ what: String) {
        pretendHereUntil = CACurrentMediaTime() + 40
        switch what {
        case "peek": replayPeek()
        case "cross": replayCross()
        case "ending": replaySignIn(.soon)
        case "ended": replaySignIn(.over)
        case "back": replaySignIn(.back)
        case "tv": replayTV()
        case "fling": replayFling()
        case "fetch": replayFetch()
        case "tickle": tickled()
        case "paw", "spin", "roll", "flip":
            mind.wake()
            Trick(rawValue: what).map { ask(for: $0) }
        case "focus": replayVisit(.focusDone(minutes: 25))
        case "talk": ears.pretend(mic: true, for: 8)
        case "music": ears.pretend(music: true, for: 25)
        case "lowbattery": household.power.pretend(Battery(percent: 19, isPluggedIn: false), for: 30)
        case "lastbattery": household.power.pretend(Battery(percent: 9, isPluggedIn: false), for: 20)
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
        executor.stroll(to: floor.clampX(body.position.x) + (floor.minX > body.position.x ? 260 : -260))
    }

    private func after(_ seconds: Double, _ what: @escaping (PetController) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self.map(what) }
    }

    private func replayTV() {
        guard peek == nil, body.mode == .grounded else { return }
        mind.wake()
        brain.interrupt(with: .watchTV, duration: 60)
        beginBehavior(.watchTV)
        after(7) { $0.zap() }
    }

    /// As your hand would: picks it up, swings it and lets go.
    private func replayFling() {
        guard peek == nil, body.mode == .grounded, !dragging else { return }
        mind.wake()
        let start = CGPoint(x: hitRect.midX, y: hitRect.midY), way: CGFloat = body.position.x > world.screens[0].midX ? -1 : 1
        mouseDown(at: start)
        for i in 1...40 {
            let t = CGFloat(i) / 40, x = start.x + way * (t < 0.6 ? 0 : (t - 0.6) * 520), y = start.y + 160 * min(1, t * 1.6) + max(0, t - 0.6) * 260
            after(Double(i) / 60) { i < 40 ? $0.mouseDragged(to: CGPoint(x: x, y: y)) : $0.mouseUp(at: CGPoint(x: x, y: y)) }
        }
    }

    private func replayFetch() {
        guard peek == nil, body.mode == .grounded else { return }
        playBall()
        after(1) { $0.replayThrow() }
        replayThrowAgain(tries: 40)
    }

    /// As soon as it's back with the ball.
    private func replayThrowAgain(tries: Int) {
        after(0.5) {
            if $0.ball?.state == .offered { $0.replayThrow() } else if tries > 0 { $0.replayThrowAgain(tries: tries - 1) }
        }
    }

    private func replayThrow() {
        guard let from = ball?.position else { return }
        let way: CGFloat = from.x > world.screens[0].midX ? -1 : 1
        mouseDown(at: from)
        for i in 1...20 {
            let p = CGPoint(x: from.x + way * CGFloat(i) * 11, y: from.y + CGFloat(i) * 9)
            after(Double(i) / 60) { i < 20 ? $0.mouseDragged(to: p) : $0.mouseUp(at: p) }
        }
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
