import XCTest
@testable import CorgiCore

final class TrickTests: XCTestCase {
    private let pet = CGRect(x: 1000, y: 0, width: 100, height: 90)

    /// Moves the hand through these places, at `speed` points a second, and returns what the pet makes of it.
    private func read(_ places: [(CGFloat, CGFloat)], speed: CGFloat = 900, pet walking: ((Double) -> CGRect)? = nil) -> [Trick] {
        var signs = HandSigns(), t = 10.0, out: [Trick] = []
        var p = CGPoint(x: places[0].0, y: places[0].1)
        _ = signs.feel(p, pet: pet, at: t)
        for (x, y) in places.dropFirst() {
            let from = p, far = hypot(x - p.x, y - p.y), steps = max(1, Int(far / speed * 30))
            for i in 1...steps {
                t += 1.0 / 30
                let k = CGFloat(i) / CGFloat(steps)
                p = CGPoint(x: from.x + (x - from.x) * k, y: from.y + (y - from.y) * k)
                if let trick = signs.feel(p, pet: walking?(t) ?? pet, at: t) { out.append(trick) }
            }
        }
        return out
    }

    private func circle(turns: Double, clockwise: Bool, from start: Double = 0, radius: CGFloat = 85, floor: CGFloat = -200) -> [(CGFloat, CGFloat)] {
        (0...Int(turns * 24)).map {
            let a = start + Double($0) / 24 * 2 * .pi * (clockwise ? -1 : 1)
            return (pet.midX + radius * CGFloat(cos(a)), max(floor, pet.midY + radius * CGFloat(sin(a))))
        }
    }

    func testOnceAroundIsASpinWhereverItStarts() {
        for clockwise in [true, false] {
            for start in stride(from: 0.0, to: 6.2, by: 0.7) {
                XCTAssertEqual(read(circle(turns: 1.3, clockwise: clockwise, from: start)), [.spin], "\(clockwise) \(start)")
            }
        }
    }

    /// With the pet at the very bottom of the screen the cursor slides along the edge under it.
    func testAlongTheBottomOfTheScreenCountsAsWell() {
        XCTAssertEqual(read(circle(turns: 1.3, clockwise: true, floor: 1)), [.spin])
    }

    func testHalfwayRoundIsNothing() {
        XCTAssertEqual(read(circle(turns: 0.7, clockwise: true)), [])
        XCTAssertEqual(read(circle(turns: 1.3, clockwise: true), speed: 150), [], "too slow to be meant")
    }

    func testOverItsHeadAndBackIsARoll() {
        let there: [(CGFloat, CGFloat)] = [(960, 30), (965, 110), (1050, 140), (1135, 110), (1140, 30)]
        XCTAssertEqual(read(there + there.reversed().dropFirst()), [.roll])
        XCTAssertEqual(read(Array(there.reversed()) + there.dropFirst()), [.roll])
        XCTAssertEqual(read(there), [], "one way is just passing by")
    }

    func testFromItUpTwiceIsABackflip() {
        let twice: [(CGFloat, CGFloat)] = [(1045, 30), (1050, 40), (1050, 130), (1050, 40), (1052, 140)]
        for speed: CGFloat in [600, 1200, 3000] { XCTAssertEqual(read(twice, speed: speed), [.flip], "\(speed)") }
        XCTAssertEqual(read(twice, speed: 150), [])
    }

    /// Up and down over its face, or to and fro over the top of its head: that's stroking it.
    func testStrokingItIsNoSign() {
        var rng = SeededRandom(seed: 9), signs = 0
        for _ in 0..<400 {
            let x = CGFloat.random(in: 1025...1075, using: &rng), low = CGFloat.random(in: 25...60, using: &rng)
            let high = CGFloat.random(in: 80...100, using: &rng), speed = CGFloat.random(in: 200...1200, using: &rng)
            signs += read((0..<12).map { (x + .random(in: -4...4, using: &rng), $0 % 2 == 0 ? low : high) }, speed: speed).count
            signs += read((0..<12).map { ($0 % 2 == 0 ? 1020 : 1080, high + .random(in: -12...6, using: &rng)) }, speed: speed).count
        }
        XCTAssertEqual(signs, 0)
    }

    func testOrdinaryMousingAroundMeansNothing() {
        // To the scroll bar behind it and back, at any height, up out of the Dock, and rubbing it.
        for y in stride(from: CGFloat(-20), through: 260, by: 20) {
            XCTAssertEqual(read([(700, y), (1300, y), (700, y), (1300, y)]), [], "\(y)")
            XCTAssertEqual(read([(700, y), (1300, y + 60), (700, y), (1300, y + 60)]), [], "\(y)")
        }
        XCTAssertEqual(read([(1050, -60), (1050, 700), (1050, -60)], speed: 2500), [])
        XCTAssertEqual(read((0...20).map { (1050 + ($0 % 2 == 0 ? -30 : 30), 45) }), [])
        var rng = SeededRandom(seed: 3)
        var signs = 0
        for _ in 0..<300 {
            signs += read((0..<12).map { _ in (.random(in: 0...1700, using: &rng), .random(in: 0...1000, using: &rng)) }, speed: 2500).count
        }
        XCTAssertEqual(signs, 0, "in an hour of pointing at things all over the screen")
    }

    func testAPetWalkingUnderAStillHandMeansNothing() {
        var signs = HandSigns()
        for i in 0..<600 {
            let x = 1000 + 150 * CGFloat(sin(Double(i) / 10)), y = 60 * CGFloat(cos(Double(i) / 10))
            XCTAssertNil(signs.feel(CGPoint(x: 1050, y: 100), pet: CGRect(x: x, y: y, width: 100, height: 90), at: Double(i) / 30))
        }
    }

    // MARK: Learning

    private let clock = FakeClock(Date(timeIntervalSince1970: 1_796_029_200))

    private func mind(xp: Int) -> PetMind {
        var s = NeedsState.fresh(at: clock.now)
        for n in Need.allCases { s[n] = 80 }
        s.careXP = xp
        s.celebratedLevel = 99
        return PetMind(needs: NeedsEngine(state: s, clock: clock), brain: Brain(rng: SeededRandom(seed: 5)), clock: clock)
    }

    private func ask(_ m: PetMind, _ trick: Trick, luck: Double) -> PetMind.Attempt? {
        defer { m.brain.interrupt(with: .idle, duration: 5); _ = m.began(.idle) }
        guard case .tries = m.asked(for: trick, .init(), luck: luck) else { return nil }
        return m.attempt
    }

    func testItGetsBetterWithPractice() {
        let m = mind(xp: 0)
        XCTAssertEqual(ask(m, .paw, luck: 0.4)?.works, false)
        XCTAssertEqual(ask(m, .paw, luck: 0.99)?.works, false)
        XCTAssertEqual(ask(m, .paw, luck: 0.99)?.works, true, "it never takes more than two wrong ones")
        for i in 4...12 { XCTAssertEqual(ask(m, .paw, luck: 0.3)?.isMastered, i == 12) }
        for _ in 0..<20 { XCTAssertEqual(ask(m, .paw, luck: 0.999)?.works, true) }
        XCTAssertEqual(Trick.stars(tries: m.needs.tries(of: .paw)), 3)
        XCTAssertEqual(m.needs.tries(of: .spin), 0)
    }

    func testItGrowsIntoTheHardOnes() {
        let m = mind(xp: 0)
        XCTAssertEqual(m.asked(for: .flip, .init(), luck: 0), .tooYoung(level: 7))
        XCTAssertEqual(m.needs.tries(of: .flip), 0)
        XCTAssertNil(m.attempt)
        XCTAssertNotNil(ask(mind(xp: 360), .flip, luck: 0))
    }

    func testPickedInTheMenuItDoesItInACallAsWell() {
        let m = mind(xp: 100)
        var senses = PetMind.Senses()
        senses.inCall = true
        XCTAssertEqual(m.asked(for: .paw, senses, luck: 0), .busy)
        XCTAssertEqual(m.asked(for: .paw, senses, plainly: true, luck: 0), .tries(.begin(.trick)))
    }

    func testItGoesBackToItsBookAfterwards() {
        let m = mind(xp: 100)
        m.brain.interrupt(with: .read, duration: 300)
        XCTAssertEqual(m.asked(for: .spin, .init(), luck: 0), .tries(.begin(.trick)))
        XCTAssertEqual(m.attempt?.pose, .trickSpin)
        m.brain.finishCurrent()
        XCTAssertEqual(m.update(dt: 0.1, .init()), [.begin(.read)])
        _ = m.began(.read)
        XCTAssertNil(m.attempt)
    }

    func testNotInTheMiddleOfSomething() {
        let m = mind(xp: 100)
        for b in [Behavior.eat, .bath, .sleep, .askCare] {
            m.brain.interrupt(with: b, duration: 30)
            XCTAssertEqual(m.asked(for: .paw, .init(), luck: 0), .busy, "\(b)")
        }
        m.brain.interrupt(with: .idle, duration: 30)
        var s = PetMind.Senses()
        s.mode = .clinging
        XCTAssertEqual(m.asked(for: .paw, s, luck: 0), .busy)
    }

    func testPracticeIsSaved() throws {
        let m = mind(xp: 100)
        _ = ask(m, .roll, luck: 0)
        let back = try JSONDecoder().decode(NeedsState.self, from: JSONEncoder().encode(m.needs.state))
        XCTAssertEqual(back.tricks, ["roll": 1])
    }
}
