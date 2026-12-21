#if canImport(AppKit)
import AppKit
import CorgiCore

/// Hiding behind a screen edge.
extension PetController {
    /// Where to hide if it was just let go next to a display's outer left or right edge, when the pack has the art.
    func edgePeekSpot() -> EdgePeek? {
        let bounds = backend.bounds(for: .peekEdge)
        let scale = world.display(at: body.position).map(targetScale(on:)) ?? drawScale
        guard let spot = EdgePeekFinder.find(feet: body.position, screens: world.screens, seams: world.seams,
                                             floors: world.segments, bounds: bounds, scale: scale),
              backend.available.contains(spot.animState) else { return nil }
        return spot
    }

    func startPeek(_ spot: EdgePeek) {
        mind.putAway()
        hushBubbles()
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

    func updatePeek(dt: TimeInterval) {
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
    func endPeek(reason: String) {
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
}
#endif
