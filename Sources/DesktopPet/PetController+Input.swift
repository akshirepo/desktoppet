#if canImport(AppKit)
import AppKit
import CorgiCore

/// Picking it up, putting it down, clicking.
extension PetController: SceneInputHandler {
    func mouseDown(at global: CGPoint) {
        if isOnBall(global) {
            takeBall(at: global)
            return
        }
        // A click on a speech or thought bubble answers it.
        if !hitRect.contains(global), let b = visibleBubble(), b.rect.contains(global) {
            bubbleTapped = true
            tapBubble(b)
            return
        }
        // The panel takes clicks while the cursor was over the corgi last tick; a roaming corgi may have moved off.
        guard hitRect.contains(global) else {
            pressPoint = nil
            return
        }
        pressPoint = global
        pressTime = CACurrentMediaTime()
        hand = HandSpeed()
        dragging = false
    }

    func mouseDragged(to global: CGPoint) {
        hand.moved(to: global, at: CACurrentMediaTime())
        if holdsBall {
            ball?.hold(at: global)
            return
        }
        guard let start = pressPoint else { return }
        // A click often comes with a little slip of the hand, more so when the pet is moving under the cursor. Only a
        // clear pull, or a smaller one after holding on for a moment, picks it up.
        let pulled = hypot(global.x - start.x, global.y - start.y)
        if !dragging && (pulled > 14 || (pulled > 6 && CACurrentMediaTime() - pressTime > 0.3)) {
            dragging = true
            mind.pickedUp()
            body.pickUp()
            sounds.play(.pickup)
            brain.interrupt(with: .dangle, duration: .infinity)
            beginBehavior(.dangle)
        }
        if dragging {
            body.moveHeld(to: CGPoint(x: global.x, y: global.y - backend.size.height * 0.8))
            refreshScreenBounds()
            clampBody()
            prepareToLetGo(at: global)
        }
    }

    /// The window edge it would hold on to if let go now: where its feet are, or where the cursor is.
    private func clingSpot(cursor: CGPoint) -> (spot: ClingSpot, contact: CGPoint)? {
        guard let spot = ClingFinder.find(body.position, windows: world.windows) ?? ClingFinder.find(cursor, windows: world.windows),
              let contact = ClingFinder.contact(spot, windows: world.windows),
              rects(placementRects(world.screens, bounds: backend.bounds(for: spot.animState)), contain: contact) else { return nil }
        return (spot, contact)
    }

    /// Loads the art for where it would end up, so letting go of it is smooth.
    private func prepareToLetGo(at cursor: CGPoint) {
        guard CACurrentMediaTime() - lastDropLook > 0.1 else { return }
        lastDropLook = CACurrentMediaTime()
        if let cling = clingSpot(cursor: cursor) {
            backend.prepare([.state(cling.spot.animState)])
        } else if let edge = edgePeekSpot() {
            backend.prepare([.bridge("enter:\(edge.animState.rawValue)"), .state(edge.animState)])
        }
    }

    /// How hard it's thrown. Over a window's edge or by the side of the screen you're most likely putting it there, if
    /// a little fast, so it takes more of a swing.
    private func throwing(at cursor: CGPoint) -> CGVector {
        let v = hand.velocity(at: CACurrentMediaTime())
        guard hypot(v.dx, v.dy) < body.config.flingAbove * 2 else { return v }
        return clingSpot(cursor: cursor) == nil && edgePeekSpot() == nil ? v : .zero
    }

    /// The button went up where nobody could tell it, at the lock screen say. It doesn't stay in your hand for that.
    func letGoIfYouHave(now: CFTimeInterval, cursor: CGPoint) {
        guard dragging || holdsBall, NSEvent.pressedMouseButtons & 1 == 0, now - hand.lastMoved > 1 else { return }
        mouseUp(at: cursor)
    }

    func mouseUp(at global: CGPoint) {
        defer {
            pressPoint = nil
            dragging = false
        }
        if holdsBall {
            throwBall()
            return
        }
        if bubbleTapped {
            bubbleTapped = false
            return
        }
        if dragging {
            body.release(hand: throwing(at: global))
            if chaseMe {
                brain.interrupt(with: .chaseMe, duration: .infinity)
                beginBehavior(.chaseMe)
            } else if body.isFlung {
                // Thrown: off it goes, and where it comes down is its home for a while.
                stayUntil = CACurrentMediaTime() + Self.stayPutSeconds
                stayX = body.position.x
                brain.interrupt(with: .fall, duration: 8)
                beginBehavior(.fall)
                if CACurrentMediaTime() - lastLine > 8 { say(mood: "flung", delay: 0.15) }
            } else if let cling = clingSpot(cursor: global) {
                // Dropped near a window edge: hold on to it for a good while.
                body.startClinging(cling.spot, at: cling.contact)
                brain.interrupt(with: .cling, duration: .random(in: brain.config.durations[.cling] ?? 1800...2400))
                beginBehavior(.cling)
            } else if let spot = edgePeekSpot() {
                // Dropped by a screen edge: it hides behind it and peeks back in for a good while.
                stayUntil = CACurrentMediaTime() + Self.stayPutSeconds
                stayX = body.position.x
                startPeek(spot)
            } else {
                // Stay where dropped: this spot is its home for a while.
                stayUntil = CACurrentMediaTime() + Self.stayPutSeconds
                stayX = body.position.x
                brain.interrupt(with: .fall, duration: 5)
                beginBehavior(.fall)
            }
        } else if let press = pressPoint {
            if isOnTV(press) { zap() } else { pet() }
        }
    }

    func rightMouseDown(_ event: NSEvent, in view: NSView) {
        onRightClick?(event, view)
    }
}
#endif
