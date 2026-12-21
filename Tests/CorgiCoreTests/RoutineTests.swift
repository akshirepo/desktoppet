import XCTest
@testable import CorgiCore

final class RoutineTests: XCTestCase {
    func ctx(hunger: Double = 70, thirst: Double = 70, energy: Double = 70, sinceInteraction: TimeInterval = 0,
             atHome: Bool = true) -> BrainContext {
        var s = NeedsState.fresh(at: Date(timeIntervalSince1970: 0))
        s.hunger = hunger
        s.thirst = thirst
        s.energy = energy
        s.happiness = 70
        return BrainContext(needs: s, lowThreshold: 30, canHop: true, atHome: atHome,
                            secondsSinceInteraction: sinceInteraction)
    }

    func brain(seed: UInt64 = 1) -> Brain { Brain(rng: SeededRandom(seed: seed)) }

    func testRunningMakesItThirstyFastestThenHungryAndTired() {
        let needs = NeedsEngine(state: .fresh(at: Date(timeIntervalSince1970: 0)), clock: FakeClock())
        let before = needs.state
        needs.exert(.hard, seconds: 5 * 60)
        XCTAssertEqual(before.thirst - needs.state.thirst, 25, accuracy: 0.01)
        XCTAssertEqual(before.hunger - needs.state.hunger, 7.5, accuracy: 0.01)
        XCTAssertEqual(before.energy - needs.state.energy, 10, accuracy: 0.01)
        let walked = needs.state
        needs.exert(.light, seconds: 60)
        XCTAssertLessThan(needs.state.thirst, walked.thirst)
        XCTAssertEqual(needs.state.energy, walked.energy)
        needs.exert(.rest, seconds: 600)
        XCTAssertEqual(needs.state.thirst, walked.thirst - 0.3, accuracy: 0.01)
        needs.exert(.hard, seconds: 3600)
        XCTAssertEqual(needs.state.thirst, 0)
    }

    func testCatchesItsBreathAfterRunning() {
        for hard in [Behavior.zoomies, .chaseMe, .ballChase, .fetch, .chaseCursor] {
            let b = brain()
            b.interrupt(with: hard, duration: 1)
            XCTAssertEqual(b.update(dt: 2, ctx()), .sit, "\(hard)")
            XCTAssertTrue(b.catchingBreath)
            b.update(dt: 30, ctx())
            XCTAssertFalse(b.catchingBreath)
        }
    }

    func testSitsAfterEating() {
        let b = brain()
        b.interrupt(with: .eat, duration: 1)
        XCTAssertEqual(b.update(dt: 2, ctx()), .sit)
        XCTAssertFalse(b.catchingBreath)
    }

    func testYawnsBeforeBedAndAfterWaking() {
        let b = brain()
        b.interrupt(with: .walk, duration: 1)
        XCTAssertEqual(b.update(dt: 2, ctx(energy: 20)), .yawn)
        XCTAssertEqual(b.update(dt: 5, ctx(energy: 20)), .sleep)
        XCTAssertEqual(b.update(dt: 500, ctx(energy: 100)), .yawn)
        XCTAssertNotEqual(b.update(dt: 5, ctx(energy: 100)), .sleep)
    }

    func testOnlyNapsWhenTired() {
        XCTAssertEqual(brain().weights(ctx(energy: 80))[.sleep], 0)
        XCTAssertGreaterThan(brain().weights(ctx(energy: 35))[.sleep]!, 0)
    }

    func testLivelyWhileYouPlayWithItAndSettledWhenYouAreBusy() {
        let engaged = brain().weights(ctx(sinceInteraction: 10)), busy = brain().weights(ctx(sinceInteraction: 900))
        for h in [Behavior.read, .music, .watchTV] { XCTAssertGreaterThan(busy[h]!, engaged[h]! * 5, "\(h)") }
        for b in [Behavior.chaseCursor, .walk, .zoomies, .wave] { XCTAssertGreaterThan(engaged[b]!, busy[b]!, "\(b)") }
        XCTAssertEqual(busy[.chaseCursor], 0)
    }

    func testHobbiesLastMinutesWhileYouAreBusyAndSecondsWhileYouPlay() {
        for seed in UInt64(1)...60 {
            let b = brain(seed: seed)
            b.interrupt(with: .idle, duration: 0)
            guard let next = b.update(dt: 0.1, ctx(energy: 80, sinceInteraction: 900)), [.read, .music, .watchTV].contains(next) else { continue }
            XCTAssertGreaterThanOrEqual(b.remaining, 180, "\(next)")
            // You come and play: it doesn't sit there reading for another five minutes.
            b.update(dt: 0.1, ctx(energy: 80, sinceInteraction: 1))
            XCTAssertLessThanOrEqual(b.remaining, 90, "\(next)")
        }
    }

    func testSometimesSticksWithAHobbyWhileYouAreBusy() {
        var repeats = 0
        for seed in UInt64(1)...200 {
            let b = brain(seed: seed)
            b.interrupt(with: .watchTV, duration: 1)
            if b.update(dt: 2, ctx(sinceInteraction: 900)) == .watchTV { repeats += 1 }
        }
        XCTAssertTrue((80...150).contains(repeats), "\(repeats)")   // 40% stick, plus fresh picks of TV
    }

    func testStaysPutAndQuietInACall() {
        var c = ctx(sinceInteraction: 5)
        c.hush = true
        let w = brain().weights(c)
        XCTAssertEqual(Set(w.filter { $0.value > 0 }.keys), [.idle, .sit, .read, .music, .watchTV])
    }

    func testAsksForWaterSoonerAfterExercise() {
        var s = NeedsState.fresh(at: Date(timeIntervalSince1970: 0))
        s.thirst = 50
        let asker = Asking()
        XCTAssertNil(asker.next(needs: s, now: Date(), blocked: false))
        XCTAssertEqual(asker.next(needs: s, now: Date(), blocked: false, afterExercise: true), .visit(.thirst))
        s.thirst = 70
        s.cleanliness = 50
        XCTAssertNil(asker.next(needs: s, now: Date(), blocked: false, afterExercise: true))
    }

    func testDrinkingIsItsOwnBehaviorAndShowsTheWaterBowl() {
        XCTAssertEqual(animState(for: .drink, mode: .grounded, isMoving: false), .drink)
        XCTAssertEqual(animState(for: .drink, mode: .airborne, isMoving: false), .fall)
        let b = brain()
        b.interrupt(with: .drink, duration: 1)
        XCTAssertEqual(b.update(dt: 2, ctx()), .sit)
        XCTAssertFalse(Behavior.autonomous.contains(.drink))
    }

    func testAfterBeingPutDownItDoesNotHeadHome() {
        var c = ctx(sinceInteraction: 900, atHome: false)
        c.secondsAwayFromHome = 3600
        XCTAssertGreaterThan(brain().weights(c)[.goHome]!, 5)
        c.stayPut = true
        XCTAssertEqual(brain().weights(c)[.goHome], 0)
    }

    func testLeashedWalksStayNearTheDropSpot() {
        let provider = FakeWindows()
        let world = World(provider: provider, screens: [CGRect(x: 0, y: 0, width: 3000, height: 900)])
        world.refresh()
        for seed in UInt64(1)...30 {
            let e = BehaviorExecutor(rng: SeededRandom(seed: seed))
            e.leash = (center: 500, radius: 300)
            let body = Body(position: CGPoint(x: 500, y: 0))
            body.step(dt: 0.01, world: world)
            e.begin(.walk, body: body, world: world, cursor: .zero)
            for _ in 0..<1500 {
                if e.step(.walk, body: body, world: world, cursor: .zero) { break }
                _ = body.step(dt: 0.02, world: world)
            }
            XCTAssertLessThanOrEqual(abs(body.position.x - 500), 305)
        }
    }
}
