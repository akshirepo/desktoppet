import XCTest
@testable import CorgiCore

final class AskingTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func needs(hunger: Double = 70, happiness: Double = 70, energy: Double = 70, cleanliness: Double = 70) -> NeedsState {
        var s = NeedsState.fresh(at: t0)
        s.hunger = hunger; s.happiness = happiness; s.energy = energy; s.cleanliness = cleanliness
        return s
    }

    func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testComesOverForTheLowestLowNeed() {
        let asking = Asking()
        XCTAssertNil(asking.next(needs: needs(), now: t0, blocked: false))
        XCTAssertNil(asking.next(needs: needs(hunger: 30), now: t0, blocked: false), "30 is not below 30")
        XCTAssertEqual(asking.next(needs: needs(hunger: 20, cleanliness: 10), now: t0, blocked: false), .visit(.cleanliness))
        XCTAssertNil(asking.next(needs: needs(hunger: 5), now: t0, blocked: true))
    }

    /// When each visit happens over a day in which nobody ever answers.
    func testIgnoredItWaitsTwiceAsLongEachTime() {
        var asking = Asking(), visits: [Double] = []
        for minute in stride(from: 0.0, to: 600, by: 1) {
            guard case .visit? = asking.next(needs: needs(hunger: 10), now: at(minute), blocked: false) else { continue }
            asking.asked(.visit(.hunger), at: at(minute))
            asking.ignored(at: at(minute))
            visits.append(minute)
        }
        XCTAssertEqual(visits, [0, 20, 60, 140, 260, 380, 500])
    }

    func testAttentionStartsThePatienceOver() {
        var asking = Asking()
        for _ in 0..<4 { asking.ignored(at: t0) }
        XCTAssertNotEqual(asking.next(needs: needs(hunger: 10), now: at(60), blocked: false), .visit(.hunger))
        asking.gotAttention(at: at(60))
        XCTAssertEqual(asking.ignoredInARow, 0)
        XCTAssertNotEqual(asking.next(needs: needs(hunger: 10), now: at(64), blocked: false), .visit(.hunger))
        XCTAssertEqual(asking.next(needs: needs(hunger: 10), now: at(65), blocked: false), .visit(.hunger))
    }

    func testHintsNowAndThenBetweenVisits() {
        var asking = Asking()
        asking.asked(.visit(.hunger), at: t0)
        asking.ignored(at: t0)
        XCTAssertNil(asking.next(needs: needs(hunger: 10), now: at(14), blocked: false))
        XCTAssertEqual(asking.next(needs: needs(hunger: 10), now: at(15), blocked: false), .hint(.hunger))
        asking.asked(.hint(.hunger), at: at(15))
        XCTAssertNil(asking.next(needs: needs(hunger: 10), now: at(16), blocked: false))
        XCTAssertEqual(asking.next(needs: needs(hunger: 10), now: at(20), blocked: false), .visit(.hunger), "a hint doesn't put off the visit")
    }

    func testHoldingOnToAWindowItHintsInsteadOfComingOver() {
        var asking = Asking()
        func ask(_ minute: Double) -> Asking.Ask? { asking.next(needs: needs(hunger: 10), now: at(minute), blocked: false, canVisit: false) }
        XCTAssertEqual(ask(0), .hint(.hunger))
        asking.asked(.hint(.hunger), at: at(0))
        XCTAssertNil(ask(14))
        XCTAssertEqual(ask(15), .hint(.hunger))
    }

    func testComesForAttentionAfterFifteenQuietMinutes() {
        var asking = Asking()
        func ask(_ quiet: Double) -> Asking.Ask? { asking.next(needs: needs(), now: at(quiet), secondsSinceInteraction: quiet * 60, blocked: false) }
        XCTAssertNil(ask(14))
        XCTAssertEqual(ask(15), .visit(.happiness))
        asking.asked(.visit(.happiness), at: at(15))
        asking.ignored(at: at(15))
        XCTAssertNil(ask(34), "it isn't unhappy, so there's nothing to hint at either")
        XCTAssertEqual(ask(35), .visit(.happiness))
    }

    func testHoldsOffUntilYouHaveSettledIn() {
        var asking = Asking()
        asking.hold(until: at(10))
        XCTAssertNil(asking.next(needs: needs(hunger: 5), now: at(9), blocked: false))
        XCTAssertEqual(asking.next(needs: needs(hunger: 5), now: at(10), blocked: false), .visit(.hunger))
    }

    func testAClockSetBackDoesNotSilenceItForDays() {
        var asking = Asking()
        asking.ignored(at: at(60 * 24 * 3))
        XCTAssertEqual(asking.next(needs: needs(hunger: 5), now: t0, blocked: false), .visit(.hunger))
    }

    func testAskForCareSettingIsOnByDefaultAndRemembered() throws {
        XCTAssertTrue(PetProfile().askForCare)
        let old = try JSONDecoder().decode(PetProfile.self, from: Data(#"{"character":"corgi"}"#.utf8))
        XCTAssertTrue(old.askForCare)
        var p = PetProfile()
        p.askForCare = false
        XCTAssertFalse(try JSONDecoder().decode(PetProfile.self, from: JSONEncoder().encode(p)).askForCare)
    }
}
