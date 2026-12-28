import XCTest
@testable import CorgiCore

final class BatteryTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_029_200)
    private func battery(_ percent: Int, plugged: Bool = false) -> Battery { Battery(percent: percent, isPluggedIn: plugged) }

    func testSaysSoOnceForEachStep() {
        var d = Drowsiness()
        XCTAssertNil(d.due(at: start))
        d.see(battery(21))
        XCTAssertNil(d.due(at: start))
        d.see(battery(20))
        XCTAssertEqual(d.due(at: start), .low)
        d.tell(.low, at: start)
        d.see(battery(11))
        XCTAssertNil(d.due(at: start + 7200), "however long that takes")
        d.see(battery(10))
        XCTAssertEqual(d.due(at: start + 7200), .last)
        d.tell(.last, at: start + 7200)
        d.see(battery(2))
        XCTAssertNil(d.due(at: start + 9000))
        d.see(battery(2, plugged: true))
        XCTAssertFalse(d.isSleepy)
        XCTAssertEqual(d.due(at: start + 9000), .back)
        d.tell(.back, at: start + 9000)
        XCTAssertNil(d.due(at: start + 9000))
    }

    func testPluggingInWithoutHavingComplainedIsNoNews() {
        var d = Drowsiness()
        d.see(battery(15))
        d.see(battery(15, plugged: true))
        XCTAssertNil(d.due(at: start))
    }

    func testALoosePlugDoesntHaveItRepeatItself() {
        var d = Drowsiness()
        d.see(battery(18))
        d.tell(.low, at: start)
        for i in 1...5 {
            d.see(battery(18, plugged: true))
            if d.due(at: start) == .back { d.tell(.back, at: start) }
            d.see(battery(18))
            XCTAssertNil(d.due(at: start + Double(i) * 60))
        }
        XCTAssertEqual(d.due(at: start + 3600), .low, "an hour later it's another time")
    }

    func testStartingOutNearlyEmptyItSaysOnlyThat() {
        var d = Drowsiness()
        d.see(battery(6))
        XCTAssertEqual(d.due(at: start), .last)
        d.tell(.last, at: start)
        XCTAssertNil(d.due(at: start))
    }

    func testAMacWithoutABatteryNeverTires() {
        var d = Drowsiness()
        d.see(nil)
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

    /// Hours of a low battery: no running about, and more asleep than awake.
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
    }
}
