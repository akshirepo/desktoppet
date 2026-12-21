import XCTest
@testable import CorgiCore

/// Lives through pretend workdays with the pet's real mind: a night with the screen locked, then nine hours of work
/// with pauses to read, lunch, and a call. What matters is how often it interrupts and how restless it looks.
final class WorkdayTests: XCTestCase {
    struct Day {
        var visits = 0, hints = 0, changes = 0, meals = 0
        var here = 0.0, awake = 0.0, begging = 0.0
        /// Seconds from sitting down to the first word and to the first ask.
        var firstHello: Double?, firstAsk: Double?
        var duringCall: [PetMind.Event] = []
        var lowest = NeedsState.fresh(at: .distantPast)
        var secondsPerChange: Double { here / Double(max(changes, 1)) }
    }

    /// - Parameter answers: clicks it a few seconds after it comes over; otherwise it's ignored all day.
    func live(seed: UInt64, answers: Bool) -> Day {
        var rng = SeededRandom(seed: seed)
        let clock = FakeClock(Date(timeIntervalSince1970: 1_796_050_800))   // a Monday, 18:00 the evening before is home time
        var start = NeedsState.fresh(at: clock.now)
        for n in Need.allCases { start[n] = 80 }
        let needs = NeedsEngine(state: start, clock: clock)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let mind = PetMind(needs: needs, brain: Brain(rng: SeededRandom(seed: seed &* 77)), clock: clock, calendar: calendar)
        needs.isAway = true
        clock.advance(15 * 3600)                                            // the screen is locked, the app still runs
        needs.isAway = false

        var day = Day(), t = 0.0, nextPause = 600.0, pauseEnd = 0.0, visitAt = 0.0, s = PetMind.Senses()
        for n in Need.allCases { day.lowest[n] = 100 }
        s.atHome = true
        s.canHop = true
        let dt = 0.25
        func give(_ b: Behavior, _ seconds: Double, _ action: () -> Void) {
            mind.brain.interrupt(with: b, duration: seconds)
            _ = mind.began(b)
            action()
            day.meals += 1
        }
        while t < 9 * 3600 {
            t += dt
            clock.advance(dt)
            if t > nextPause {
                pauseEnd = t + .random(in: 60...420, using: &rng)
                nextPause = pauseEnd + .random(in: 300...1500, using: &rng)
            }
            let lunch = t > 3 * 3600 && t < 3.75 * 3600
            s.inCall = t > 5 * 3600 && t < 5.75 * 3600
            s.idleSeconds = t < pauseEnd || lunch ? s.idleSeconds + dt : 0
            s.mode = mind.brain.current == .askCare || mind.brain.current == .ballChase ? .roaming : .grounded
            s.ballInPlay = mind.brain.current == .ballChase
            let events = mind.update(dt: dt, s)
            if s.inCall { day.duringCall += events.filter { if case .begin = $0 { return false }; return true } }
            for e in events {
                switch e {
                case .begin(let b):
                    if s.idleSeconds < 60 { day.changes += 1 }
                    _ = mind.began(b)
                    if b == .askCare {
                        day.visits += 1
                        day.firstAsk = day.firstAsk ?? t
                        visitAt = t
                    }
                case .hint:
                    day.hints += 1
                    day.firstAsk = day.firstAsk ?? t
                case .moment: day.firstHello = day.firstHello ?? t
                default: break
                }
            }
            needs.exert(mind.brain.current.exertion, seconds: dt)
            if mind.brain.current == .walk && mind.brain.remaining < 0 { mind.brain.finishCurrent() }
            if answers, t - visitAt > 5, let need = mind.answer() {
                switch need {
                case .hunger: give(.eat, 4) { needs.feed() }
                case .thirst: give(.drink, 6) { needs.drink() }
                case .cleanliness: give(.bath, 4) { needs.bath() }
                case .energy: give(.sleep, 120) {}
                case .happiness: give(.ballChase, 12) { needs.play() }
                }
            }
            for n in Need.allCases { day.lowest[n] = min(day.lowest[n], needs.state[n]) }
            if s.idleSeconds < 60 {
                day.here += dt
                if !mind.brain.current.countsAsSleep {
                    day.awake += dt
                    if [.beg, .askCare].contains(mind.brain.current) { day.begging += dt }
                }
            }
        }
        return day
    }

    private func days(answers: Bool) -> [Day] { (1...12).map { live(seed: $0, answers: answers) } }

    private func mean(_ d: [Day], _ f: (Day) -> Double) -> Double { d.map(f).reduce(0, +) / Double(d.count) }

    func report(_ d: [Day], _ name: String) {
        print("WORKDAY \(name): \(mean(d) { Double($0.visits) }) visits, \(mean(d) { Double($0.hints) }) hints, "
            + "\(Int(mean(d) { $0.secondsPerChange })) s per change, \((mean(d) { $0.begging / $0.awake } * 1000).rounded() / 10)% begging, "
            + "hello after \(Int(mean(d) { $0.firstHello ?? -1 })) s, first ask after \(Int(mean(d) { $0.firstAsk ?? -1 }) / 60) min, "
            + "lowest \(Need.allCases.map { n in "\(n) \(Int(mean(d) { $0.lowest[n] }))" }.joined(separator: " "))")
    }

    func testABusyDayIsLeftInPeace() {
        let d = days(answers: false)
        report(d, "ignored")
        XCTAssertLessThan(mean(d) { Double($0.visits) }, 9)
        XCTAssertLessThan(mean(d) { Double($0.hints) }, 30)
        XCTAssertGreaterThan(mean(d) { $0.secondsPerChange }, 60, "it should settle down, not flicker between activities")
        XCTAssertLessThan(mean(d) { $0.begging / $0.awake }, 0.03)
    }

    func testLookedAfterItKeepsComingOver() {
        let d = days(answers: true)
        report(d, "answered")
        let visits = mean(d) { Double($0.visits) }
        XCTAssertGreaterThan(visits, 3, "it should still come over: that's half the fun")
        // Left alone for a quarter of an hour it comes over, so a day of answering every visit has about 32 at most.
        XCTAssertLessThan(visits, 34)
    }

    func testSaysHelloInTheMorningBeforeItAsksForAnything() {
        for d in days(answers: false) {
            XCTAssertLessThan(d.firstHello ?? .infinity, 5)
            XCTAssertGreaterThan(d.firstAsk ?? .infinity, 9 * 60)
        }
    }

    func testKeepsQuietInACall() {
        for d in days(answers: true) { XCTAssertEqual(d.duringCall.filter { $0 != .wokeUp }, []) }
    }
}
