import XCTest
@testable import CorgiCore

final class PetMindTests: XCTestCase {
    let clock = FakeClock(Date(timeIntervalSince1970: 1_796_029_200))     // 2026-11-30 09:00 UTC
    var senses = PetMind.Senses()

    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    func mind(_ change: (inout NeedsState) -> Void = { _ in }) -> PetMind {
        var s = NeedsState.fresh(at: clock.now)
        for n in Need.allCases { s[n] = 80 }
        s.celebratedLevel = 1
        s.celebratedDays = 0
        change(&s)
        return PetMind(needs: NeedsEngine(state: s, clock: clock), brain: Brain(rng: SeededRandom(seed: 5)), clock: clock, calendar: utc)
    }

    /// Runs for `seconds` and returns everything but the ordinary changes of activity.
    @discardableResult
    func run(_ m: PetMind, _ seconds: Double, dt: Double = 0.5) -> [PetMind.Event] {
        var out: [PetMind.Event] = []
        var left = seconds
        while left > 0 {
            left -= dt
            clock.advance(dt)
            for e in m.update(dt: dt, senses) {
                if case .begin(let b) = e {
                    _ = m.began(b)
                    senses.mode = b == .askCare || b == .ballChase ? .roaming : .grounded
                    if ![.askCare, .greet, .beg, .yawn, .idleSleep].contains(b) { continue }
                }
                out.append(e)
            }
        }
        return out
    }

    func testAnUnansweredVisitEndsAsIgnored() {
        let m = mind { $0.hunger = 10 }
        XCTAssertEqual(run(m, 2), [.begin(.askCare)])
        XCTAssertEqual(m.askingFor, .hunger)
        run(m, 20)
        XCTAssertNil(m.askingFor)
        XCTAssertEqual(m.asking.ignoredInARow, 1)
        XCTAssertFalse(run(m, 14 * 60).contains(.begin(.askCare)))
    }

    /// It picks something new and in the same moment decides to come over: only the visit starts.
    func testAVisitReplacesWhatWasPickedInTheSameMoment() {
        for _ in 0..<20 {
            let m = mind { $0.hunger = 10 }
            senses.mode = .grounded
            clock.advance(2)
            m.brain.interrupt(with: .idle, duration: 1)
            XCTAssertEqual(m.update(dt: 2, senses), [.begin(.askCare)])
            XCTAssertFalse(m.began(.askCare))
            XCTAssertEqual(m.askingFor, .hunger)
        }
    }

    func testAnsweringGivesTheNeedAndIsNotIgnoring() {
        let m = mind { $0.thirst = 10 }
        run(m, 3)
        XCTAssertEqual(m.answer(), .thirst)
        XCTAssertNil(m.answer())
        m.brain.interrupt(with: .drink, duration: 6)
        XCTAssertFalse(m.began(.drink))
        XCTAssertEqual(m.asking.ignoredInARow, 0)
    }

    /// Feeding it from the menu while it stands there asking used to end in a tear.
    func testAnythingYouDoForItWhileItAsksIsNotIgnoring() {
        for picked in [false, true] {
            let m = mind { $0.hunger = 10 }
            senses.mode = .grounded
            run(m, 3)
            XCTAssertEqual(m.brain.current, .askCare)
            clock.advance(1)
            if picked { m.pickedUp() } else { m.gotAttention() }
            m.brain.interrupt(with: picked ? .dangle : .eat, duration: 4)
            XCTAssertFalse(m.began(m.brain.current))
        }
    }

    func testACallOrFullScreenCallsOffAVisitWithoutBlame() {
        for call in [true, false] {
            let m = mind { $0.hunger = 10 }
            senses = PetMind.Senses()
            run(m, 3)
            XCTAssertEqual(m.brain.current, .askCare)
            if call { senses.inCall = true } else { senses.fullScreen = true }
            run(m, 1)
            XCTAssertNil(m.askingFor)
            XCTAssertNotEqual(m.brain.current, .askCare)
            XCTAssertEqual(m.asking.ignoredInARow, 0)
        }
    }

    func testAfterACallItWaitsAWhileLongerButNotAfterDictatingASentence() {
        for (length, quiet) in [(2700.0, 590.0), (8, 0)] {
            let m = mind { $0.hunger = 10 }
            senses = PetMind.Senses()
            senses.inCall = true
            run(m, length)
            senses.inCall = false
            if quiet > 0 { XCTAssertFalse(run(m, quiet).contains(.begin(.askCare))) }
            // Within minutes, that is: it may be dozing over its book just then.
            XCTAssertTrue(run(m, 550).contains(.begin(.askCare)))
        }
    }

    func testLockingTheScreenCallsOffAVisit() {
        let m = mind { $0.hunger = 10 }
        run(m, 3)
        m.isPaused = true
        clock.advance(15 * 3600)
        m.isPaused = false
        XCTAssertNil(m.askingFor)
        senses.mode = .grounded
        XCTAssertEqual(run(m, 300), [.begin(.greet), .moment(.welcome(mood: "welcomeBack"))])
        XCTAssertEqual(m.asking.ignoredInARow, 0)
    }

    /// Two wide displays are farther across than fourteen seconds of running.
    func testTheTripDoesNotCountAsWaiting() {
        let m = mind { $0.hunger = 10 }
        senses.onItsWay = true
        run(m, 25)
        XCTAssertEqual(m.brain.current, .askCare)
        senses.onItsWay = false
        run(m, 12)
        XCTAssertEqual(m.brain.current, .askCare)
        senses.onItsWay = true                      // you moved on: it follows, but doesn't start over
        run(m, 3)
        XCTAssertNotEqual(m.brain.current, .askCare)
        XCTAssertEqual(m.asking.ignoredInARow, 1)
    }

    func testATripThatNeverEndsIsGivenUp() {
        let m = mind { $0.hunger = 10 }
        senses.onItsWay = true
        run(m, 60)
        XCTAssertNil(m.askingFor)
    }

    func testOnAWindowEdgeItShowsWhatItCouldDoWith() {
        let m = mind { $0.hunger = 10 }
        m.brain.interrupt(with: .cling, duration: 2400)
        var hints = 0
        for _ in 0..<(33 * 60) {
            senses.mode = .clinging
            clock.advance(1)
            for e in m.update(dt: 1, senses) {
                XCTAssertEqual(e, .hint(.hunger))
                hints += 1
            }
        }
        XCTAssertEqual(hints, 3)
    }

    func testAskForCareOffStopsAVisitAndEverythingAfter() {
        let m = mind { $0.hunger = 10 }
        run(m, 3)
        m.asksForCare = false
        XCTAssertNil(m.askingFor)
        senses.mode = .grounded
        XCTAssertEqual(run(m, 3600).filter { $0 == .begin(.askCare) || $0 == .hint(.hunger) }, [])
    }

    func testSaysGoodMorningThenLeavesYouToIt() {
        let m = mind { $0.hunger = 10 }
        m.needs.isAway = true
        clock.advance(15 * 3600 + 8 * 3600)                              // the next morning, 08:00
        m.needs.isAway = false
        let first = run(m, 2)
        XCTAssertEqual(first, [.begin(.greet), .moment(.welcome(mood: "morning"))])
        XCTAssertEqual(run(m, 9 * 60).filter { $0 == .begin(.askCare) || $0 == .begin(.beg) }, [])
        XCTAssertTrue(run(m, 3 * 60).contains(.begin(.askCare)))
    }

    func testIsJustPleasedAfterAShortBreak() {
        let m = mind()
        run(m, 5)
        senses.idleSeconds = 1200
        run(m, 1200)
        senses.idleSeconds = 0
        XCTAssertEqual(run(m, 2), [.moment(.glance)])
        senses.idleSeconds = 200
        run(m, 200)
        senses.idleSeconds = 0
        XCTAssertEqual(run(m, 2), [.wokeUp], "a pause to read isn't being away")
    }

    /// Anything else in the same moment would cut the stretch short.
    func testWakingUpIsAllItDoesAtOnce() {
        let m = mind()
        senses.idleSeconds = 200
        run(m, 200)
        XCTAssertEqual(m.brain.current, .idleSleep)
        senses.idleSeconds = 0
        clock.advance(0.5)
        XCTAssertEqual(m.update(dt: 0.5, senses), [.wokeUp])
    }

    func testAnHourOnACallIsNotBeingAway() {
        let m = mind()
        run(m, 5)
        senses.idleSeconds = 100
        senses.inCall = true
        run(m, 3600)
        senses.idleSeconds = 0
        senses.inCall = false
        XCTAssertFalse(run(m, 60).contains { if case .moment = $0 { return true }; return false })
    }

    func testPutAwayItSaysNothingAndKeepsQuietAfterItComesOut() {
        let m = mind { for n in Need.allCases { $0[n] = 10 } }
        m.pickedUp()
        m.brain.interrupt(with: .peek, duration: .infinity)
        _ = m.began(.peek)
        m.putAway()
        senses.hiding = true
        senses.mode = .peeking
        clock.advance(3600 * 5)
        XCTAssertEqual(run(m, 35 * 60), [], "not even hello")
        senses.hiding = false
        senses.mode = .grounded
        m.brain.finishCurrent()
        XCTAssertEqual(run(m, 9 * 60).filter { $0 == .begin(.askCare) || $0 == .begin(.beg) }, [])
    }

    func testRestsWhilePutAway() {
        let m = mind()
        senses.hiding = true
        senses.mode = .peeking
        run(m, 3600, dt: 1)
        XCTAssertEqual(m.needs.state.hunger, 78, accuracy: 0.1)
    }

    func testCelebratesANewLevelOnce() {
        let m = mind { $0.careXP = 9 }
        XCTAssertFalse(run(m, 5).contains(.moment(.level(2))))
        m.needs.feed()
        XCTAssertTrue(run(m, 5).contains(.moment(.level(2))))
        XCTAssertFalse(run(m, 60).contains(.moment(.level(2))))
    }

    func testAnOldSaveDoesNotCelebrateWhatIsLongPast() {
        let m = mind { $0.careXP = 1497; $0.celebratedLevel = nil; $0.celebratedDays = nil; $0.firstMet = clock.now.addingTimeInterval(-69 * 86400) }
        m.launched(after: 30)
        XCTAssertEqual(run(m, 30), [.begin(.greet), .moment(.welcome(mood: "hello"))])
        XCTAssertEqual(m.needs.state.celebratedLevel, 13)
        XCTAssertEqual(m.needs.state.celebratedDays, 50)
    }

    func testCountsTheDaysTogetherWhenItSaysHello() {
        let m = mind { $0.firstMet = clock.now.addingTimeInterval(-99 * 86400); $0.celebratedDays = 50 }
        run(m, 5)
        m.needs.isAway = true
        clock.advance(23 * 3600)
        m.needs.isAway = false
        XCTAssertEqual(run(m, 2), [.begin(.greet), .moment(.welcome(mood: "morning")), .moment(.daysTogether(100))])
    }

    func testMilestones() {
        XCTAssertEqual([0, 6, 7, 29, 30, 69, 99, 100, 364, 365, 399, 400, 730, 800].map(Moments.milestone(days:)),
                       [0, 0, 7, 7, 30, 50, 50, 100, 300, 365, 365, 400, 730, 800])
        XCTAssertEqual([7, 30, 100, 365, 730].map(Moments.text(days:)),
                       ["A week together ♡", "30 days together ♡", "100 days together ♡", "One year together ♡", "2 years together ♡"])
    }

    func testWhatItSaysDependsOnWhenYouComeBack() {
        func back(_ hour: Int, after hours: Double) -> Moment? {
            let now = utc.date(bySettingHour: hour, minute: 0, second: 0, of: clock.now)!
            return Moments.comingBack(after: hours * 3600, lastSeen: now.addingTimeInterval(-hours * 3600), now: now, calendar: utc)
        }
        XCTAssertNil(back(10, after: 0.1))
        XCTAssertEqual(back(10, after: 0.5), .glance)
        XCTAssertEqual(back(10, after: 14), .welcome(mood: "morning"))
        XCTAssertEqual(back(11, after: 2), .welcome(mood: "welcomeBack"))
        XCTAssertEqual(back(15, after: 20), .welcome(mood: "welcomeBack"))
    }

    // MARK: A sign-in that's ending

    private func signedIn(for minutes: Double) -> PetMind {
        let m = mind()
        m.signIn.see(expires: clock.now + minutes * 60, at: clock.now)
        return m
    }

    func testComesOverWhenYourSignInIsAboutToEnd() {
        let m = signedIn(for: 31)
        XCTAssertEqual(run(m, 50), [])
        XCTAssertEqual(run(m, 20), [.begin(.askCare)])
        XCTAssertEqual(m.errand, .signIn(.soon))
        XCTAssertNil(m.askingFor)
        run(m, 30)
        XCTAssertNil(m.errand)
        XCTAssertEqual(m.asking.ignoredInARow, 0)                       // you didn't ignore it, it only told you
        m.gotAttention()
        XCTAssertFalse(run(m, 14 * 60).contains(.begin(.askCare)))      // told once
        XCTAssertTrue(run(m, 6 * 60).contains(.begin(.askCare)))        // and once more when it's close
    }

    func testItIsScaredOnlyOnceYourSignInHasRunOut() {
        let m = signedIn(for: 2)
        run(m, 3)
        XCTAssertEqual(m.errand, .signIn(.last))
        XCTAssertNil(m.face)
        run(m, 60)
        senses.mode = .grounded
        XCTAssertTrue(run(m, 60).contains(.begin(.askCare)))
        XCTAssertEqual(m.errand, .signIn(.over))
        XCTAssertEqual(m.face, .scared)
        run(m, 20)
        XCTAssertNil(m.face)
        XCTAssertFalse(run(m, 5 * 60).contains(.begin(.askCare)))       // once is enough
    }

    func testItComesOverHappyWhenYouAreSignedInAgain() {
        let m = signedIn(for: 1)
        run(m, 5 * 60)
        XCTAssertNil(m.errand)
        m.signIn.see(expires: clock.now + 20 * 3600, at: clock.now)
        senses.mode = .grounded
        XCTAssertEqual(run(m, 3), [.begin(.askCare)])
        XCTAssertEqual(m.errand, .signIn(.back))
        XCTAssertEqual(m.face, .happy)
        run(m, 30)
        XCTAssertNil(m.face)
        XCTAssertFalse(run(m, 5 * 60).contains(.begin(.askCare)))
    }

    /// Scared by your cursor when you sign in: it changes its face there and then, and stays to say so.
    func testItCheersUpOnTheSpotWhenYouSignIn() {
        let m = signedIn(for: 0)
        run(m, 10)
        XCTAssertEqual(m.face, .scared)
        m.signIn.see(expires: clock.now + 20 * 3600, at: clock.now)
        XCTAssertEqual(run(m, 1), [])
        XCTAssertEqual(m.face, .happy)
        run(m, 12)
        XCTAssertEqual(m.errand, .signIn(.back))
        run(m, 5)
        XCTAssertNil(m.errand)
        senses.mode = .grounded
        XCTAssertFalse(run(m, 5 * 60).contains(.begin(.askCare)))
    }

    func testAClickOnTheReminderIsHeard() {
        let m = signedIn(for: 20)
        run(m, 3)
        XCTAssertEqual(m.errand, .signIn(.soon))
        XCTAssertNil(m.answer())
        XCTAssertNil(m.errand)
        run(m, 1)
        XCTAssertNotEqual(m.brain.current, .askCare)
        XCTAssertFalse(run(m, 5 * 60).contains(.begin(.askCare)))
    }

    /// Ask for Care is about what it wants. This is about what you need.
    func testRemindsYouWithAskForCareOffButNotWithTheReminderOff() {
        let m = signedIn(for: 20)
        m.asksForCare = false
        XCTAssertEqual(run(m, 3), [.begin(.askCare)])
        let off = signedIn(for: 20)
        off.asksForCare = false
        off.remindsOfSignIn = false
        senses.mode = .grounded
        XCTAssertEqual(run(off, 60), [])
    }

    func testInACallItWaitsAndSaysOnlyTheLastOneQuietly() {
        let m = signedIn(for: 25)
        senses.inCall = true
        XCTAssertEqual(run(m, 14 * 60), [])
        XCTAssertEqual(run(m, 2 * 60), Array(repeating: .signIn(.last), count: 3))
        XCTAssertEqual(run(m, 5 * 60), [])
    }

    func testAnUnfinishedReminderIsMadeAgainAfterTheCall() {
        let m = signedIn(for: 25)
        senses.onItsWay = true
        XCTAssertEqual(run(m, 2), [.begin(.askCare)])
        senses.inCall = true
        run(m, 60)
        XCTAssertNil(m.errand)
        (senses.inCall, senses.onItsWay, senses.mode) = (false, false, .grounded)
        XCTAssertEqual(run(m, 90).filter { $0 == .begin(.askCare) }.count, 1)
    }

    func testPutAwayItComesOutForTheLastReminderOnly() {
        let m = signedIn(for: 25)
        senses.hiding = true
        senses.mode = .peeking
        m.brain.interrupt(with: .peek, duration: .infinity)
        XCTAssertEqual(run(m, 14 * 60), [])
        XCTAssertTrue(run(m, 90).contains(.begin(.askCare)))
    }

    func testItWakesUpToRemindYou() {
        let m = signedIn(for: 25)
        m.brain.interrupt(with: .sleep, duration: 600)
        _ = m.began(.sleep)
        XCTAssertEqual(run(m, 3), [.begin(.askCare)])
        XCTAssertFalse(m.needs.state.isAsleep)
    }

    func testAwayFromTheComputerItTellsYouWhenYoureBack() {
        let m = signedIn(for: 25)
        senses.idleSeconds = 300
        XCTAssertFalse(run(m, 40 * 60).contains { $0 == .begin(.askCare) || $0 == .signIn(.over) })
        senses.idleSeconds = 0
        senses.mode = .grounded
        XCTAssertTrue(run(m, 60).contains(.begin(.askCare)))
        XCTAssertEqual(m.signIn.due(at: clock.now), nil)
    }

    func testFollowingYouItJustSaysIt() {
        let m = signedIn(for: 25)
        senses.chasingYou = true
        senses.mode = .roaming
        m.brain.interrupt(with: .chaseMe, duration: .infinity)
        XCTAssertEqual(run(m, 30), Array(repeating: .signIn(.soon), count: 3))
    }
}
