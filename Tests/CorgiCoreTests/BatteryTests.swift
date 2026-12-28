import XCTest
@testable import CorgiCore

final class BatteryTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_029_200)
    private func battery(_ percent: Int, plugged: Bool = false) -> Battery { Battery(percent: percent, isPluggedIn: plugged) }

    func testSaysSoOnceForEachStep() {
        var d = Drowsiness()
        XCTAssertNil(d.due(at: start))
        d.see(battery(21), at: start)
        XCTAssertNil(d.due(at: start))
        d.see(battery(20), at: start)
        XCTAssertEqual(d.due(at: start), .low)
        d.tell(.low, at: start)
        d.see(battery(11), at: start)
        XCTAssertNil(d.due(at: start + 7200), "however long that takes")
        d.see(battery(10), at: start)
        XCTAssertEqual(d.due(at: start + 7200), .last)
        d.tell(.last, at: start + 7200)
        d.see(battery(2), at: start)
        XCTAssertNil(d.due(at: start + 9000))
        d.see(battery(2, plugged: true), at: start + 9000)
        XCTAssertFalse(d.isSleepy)
        XCTAssertEqual(d.due(at: start + 9000), .back)
        d.tell(.back, at: start + 9000)
        XCTAssertNil(d.due(at: start + 9000))
    }

    func testPluggingInWithoutHavingComplainedIsNoNews() {
        var d = Drowsiness()
        d.see(battery(15), at: start)
        d.see(battery(15, plugged: true), at: start)
        XCTAssertNil(d.due(at: start))
    }

    func testALoosePlugDoesntHaveItRepeatItself() {
        var d = Drowsiness()
        d.see(battery(18), at: start)
        d.tell(.low, at: start)
        for i in 1...5 {
            d.see(battery(18, plugged: true), at: start + Double(i) * 60)
            if d.due(at: start) == .back { d.tell(.back, at: start) }
            d.see(battery(18), at: start + Double(i) * 60)
            XCTAssertNil(d.due(at: start + Double(i) * 60))
        }
        XCTAssertEqual(d.due(at: start + 3600), .low, "an hour later it's another time")
    }

    /// You charged it with the lid shut, or in a call: it never got to say so, and the next time is a new time.
    func testAChargeItCouldNotMentionStillCounts() {
        var d = Drowsiness()
        d.see(battery(10), at: start)
        d.tell(.last, at: start)
        d.see(battery(60, plugged: true), at: start + 3600)
        XCTAssertEqual(d.due(at: start + 3600), .back)
        d.see(battery(90), at: start + 7200)
        XCTAssertNil(d.due(at: start + 7200))
        d.see(battery(20), at: start + 30000)
        XCTAssertEqual(d.due(at: start + 30000), .low)
        d.tell(.low, at: start + 30000)
        d.see(battery(10), at: start + 32000)
        XCTAssertEqual(d.due(at: start + 32000), .last)
    }

    func testBackOnItsFeetIsOldNewsAfterALongCall() {
        var d = Drowsiness()
        d.see(battery(9), at: start)
        d.tell(.last, at: start)
        for t in stride(from: 60.0, through: 3600, by: 60) { d.see(battery(40, plugged: true), at: start + t) }
        XCTAssertNil(d.due(at: start + 3600))
        d.see(battery(80), at: start + 3700)
        d.see(battery(80, plugged: true), at: start + 3710)
        XCTAssertNil(d.due(at: start + 3710))
    }

    func testStartingOutNearlyEmptyItSaysOnlyThat() {
        var d = Drowsiness()
        d.see(battery(6), at: start)
        XCTAssertEqual(d.due(at: start), .last)
        d.tell(.last, at: start)
        XCTAssertNil(d.due(at: start))
    }

    func testAMacWithoutABatteryNeverTires() {
        var d = Drowsiness()
        d.see(nil, at: start)
        XCTAssertFalse(d.isSleepy)
        XCTAssertNil(d.due(at: start))
    }

    // MARK: In the pet's day

    private let clock = FakeClock(Date(timeIntervalSince1970: 1_796_029_200))
    private var senses = PetMind.Senses()

    private func mind() -> PetMind {
        var s = NeedsState.fresh(at: clock.now)
        for n in Need.allCases { s[n] = 80 }
        s.celebratedLevel = 1
        s.celebratedDays = 0
        return PetMind(needs: NeedsEngine(state: s, clock: clock), brain: Brain(rng: SeededRandom(seed: 5)), clock: clock)
    }

    @discardableResult
    private func run(_ m: PetMind, _ seconds: Double) -> [PetMind.Event] {
        var out: [PetMind.Event] = []
        for _ in 0..<Int(seconds * 2) {
            clock.advance(0.5)
            for e in m.update(dt: 0.5, senses) {
                if case .begin(let b) = e {
                    _ = m.began(b)
                    senses.mode = b == .askCare ? .roaming : .grounded
                }
                out.append(e)
            }
        }
        return out
    }

    func testItYawnsAndSaysSoThenTakesANapUntilYouPlugItIn() {
        let m = mind()
        senses.battery = battery(20)
        XCTAssertEqual(Array(run(m, 1).suffix(2)), [.begin(.yawn), .tell(.battery(.low))])
        run(m, 10)
        XCTAssertEqual(m.brain.current, .sleep)
        senses.battery = battery(20, plugged: true)
        XCTAssertTrue(run(m, 1).contains(.tell(.battery(.back))))
        XCTAssertFalse(m.brain.current.countsAsSleep, "wide awake")
        XCTAssertFalse(run(m, 600).contains(.tell(.battery(.back))))
    }

    func testNearlyEmptyItComesOverAndCheersUpWhenYouPlugItIn() {
        let m = mind()
        senses.battery = battery(10)
        XCTAssertEqual(run(m, 1).last, .begin(.askCare))
        XCTAssertEqual(m.errand, .battery(.last))
        XCTAssertEqual(m.face, .yawn)
        senses.battery = battery(10, plugged: true)
        run(m, 1)
        XCTAssertEqual(m.errand, .battery(.back))
        XCTAssertEqual(m.face, .happy)
        run(m, 20)
        XCTAssertNil(m.errand)
        XCTAssertFalse(run(m, 600).contains { if case .tell = $0 { return true } else { return $0 == .begin(.askCare) } })
    }

    func testInFullScreenItOnlyMentionsWhatCantWait() {
        let m = mind()
        senses.fullScreen = true
        senses.battery = battery(15)
        XCTAssertFalse(run(m, 60).contains(.tell(.battery(.low))))
        senses.battery = battery(9)
        XCTAssertTrue(run(m, 5).contains(.tell(.battery(.last))))
    }

    func testOnlyTheLeadingPetMentionsIt() {
        let m = mind()
        m.isLead = false
        senses.battery = battery(9)
        XCTAssertFalse(run(m, 120).contains { if case .tell = $0 { return true } else { return $0 == .begin(.askCare) } })
        XCTAssertTrue(m.drowsiness.isSleepy, "it feels it all the same")
    }

    /// An hour of a low battery: no running about, and a good part of it asleep.
    func testASleepyPetTakesItEasy() {
        let m = mind()
        senses.battery = battery(18)
        var asleep = 0.0
        for _ in 0..<120 {
            let events = run(m, 30)
            for lively in [Behavior.zoomies, .chaseCursor, .hopToWindow, .ballChase, .playBall] { XCTAssertFalse(events.contains(.begin(lively))) }
            if m.brain.current.countsAsSleep { asleep += 30 }
        }
        XCTAssertGreaterThan(asleep, 1200)
        XCTAssertLessThan(asleep, 2900, "it's up now and then, with its book or to ask for something")
    }
}
