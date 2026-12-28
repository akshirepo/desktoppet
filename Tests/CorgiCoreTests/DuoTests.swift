import XCTest
@testable import CorgiCore

/// Two pets that do as they're told, as far as `Duo` can tell.
private final class Pair {
    static let floor = FloorSegment(kind: .ground(screen: 0), y: 0, minX: 0, maxX: 1400)
    let duo: Duo
    var pets: [Duo.One]
    var setting = Duo.Setting()
    var time = 0.0
    var log: [(time: Double, cue: Duo.Cue)] = []
    /// Where each is going, and what its pose is and since when.
    private var goals: [(x: CGFloat, right: Bool, speed: CGFloat)?] = [nil, nil]
    private(set) var poses: [(pose: AnimState?, since: Double)] = [(nil, 0), (nil, 0)]
    private var isSet = [false, false]
    private var next: [AnimState?] = [nil, nil]
    private var left: [Double] = [.infinity, .infinity]

    init(_ xs: [CGFloat] = [300, 700], seed: UInt64 = 1, _ behaviors: [Behavior] = [.idle, .idle]) {
        duo = Duo(rng: SeededRandom(seed: seed))
        pets = zip(xs, behaviors).map { Duo.One(behavior: $1, x: $0, floor: Self.floor) }
        pets[1].facingRight = false
        for i in 0...1 { free(i) }
    }

    private func free(_ i: Int) {
        pets[i].isFree = pets[i].behavior != .together
        pets[i].isAtEase = pets[i].isFree
    }

    func does(_ i: Int, _ b: Behavior) {
        pets[i].behavior = b
        goals[i] = nil
        poses[i] = (nil, time)
        free(i)
    }

    func run(_ seconds: Double, until done: (() -> Bool)? = nil) {
        let end = time + seconds
        while time < end, done?() != true { tick() }
    }

    func tick(_ dt: Double = 1.0 / 30) {
        time += dt
        for i in 0...1 {
            if let g = goals[i], pets[i].behavior == .together, !pets[i].isThere {
                let dx = g.x - pets[i].x, step = g.speed * CGFloat(dt)
                pets[i].isMoving = abs(dx) > step
                pets[i].x = pets[i].isMoving ? pets[i].x + (dx < 0 ? -step : step) : g.x
                pets[i].facingRight = pets[i].isMoving ? dx > 0 : g.right
                pets[i].isThere = !pets[i].isMoving
                if pets[i].isThere { poses[i] = (next[i], time) }
            }
            let into = time - poses[i].since
            pets[i].isDone = (poses[i].pose == .nuzzle && into > 2.7) || (poses[i].pose == .pass && into > 1.125)
            pets[i].isReady = isSet[i] && poses[i].pose == .ready && into > 0.6
        }
        for cue in duo.update(dt: dt, pets, setting) {
            log.append((time, cue))
            follow(cue)
        }
    }

    private func follow(_ cue: Duo.Cue) {
        switch cue {
        case .go(let i, let x, let right, let running, let pose):
            if pets[i].behavior != .together { does(i, .together) }
            pets[i].isThere = false
            poses[i] = (nil, time)
            next[i] = pose
            goals[i] = (x, right, running ? 240 : 70)
        case .pose(let i, let pose): poses[i] = (pose, time)
        case .getSet(let i, let pose): isSet[i] = pose != nil
        case .begin(let i, let b, _): does(i, b)
        case .watchAlong(let i, _): does(i, .watchTV)
        case .part(let i): does(i, .idle)
        case .aside(let i, let x):
            pets[i].x = x
            does(i, .idle)
        default: break
        }
    }

    func times(_ match: (Duo.Cue) -> Bool) -> [Double] { log.filter { match($0.cue) }.map(\.time) }
    func count(_ match: (Duo.Cue) -> Bool) -> Int { times(match).count }
}

private func isKick(_ c: Duo.Cue) -> Bool { if case .kicked = c { return true } else { return false } }

final class DuoTests: XCTestCase {
    func testTheyMeetWithTheirNoses() {
        let pair = Pair()
        pair.pets[0].touch = 1
        pair.pets[1].touch = 0.875
        pair.run(20) { pair.log.contains { $0.cue == .hearts } }
        XCTAssertEqual(pair.log.last?.cue, .enjoyed(1))
        XCTAssertEqual(pair.pets[1].x - pair.pets[0].x, pair.pets[0].nose + pair.pets[1].nose, accuracy: 0.01)
        XCTAssertTrue(pair.pets[0].facingRight)
        XCTAssertFalse(pair.pets[1].facingRight)
        // The one that takes longer to lean over started first, and they get there together.
        let starts = (0...1).map { i in pair.times { $0 == .pose(i, .nuzzle) }[0] }
        XCTAssertEqual(starts[1] - starts[0], 0.125, accuracy: 0.05)
        XCTAssertEqual(pair.times { $0 == .hearts }[0] - starts[0], 1, accuracy: 0.05)
        pair.run(8)
        XCTAssertEqual(pair.pets.map(\.behavior), [.idle, .idle])
    }

    func testItWaitsUntilBothHaveTimeForIt() {
        let pair = Pair()
        pair.pets[1].isFree = false
        pair.run(60)
        XCTAssertTrue(pair.log.isEmpty)
        pair.pets[1].isFree = true
        pair.run(10)
        XCTAssertFalse(pair.log.isEmpty)
    }

    func testTheOneOnAWindowIsLeftAlone() {
        let pair = Pair()
        pair.pets[1].floor = FloorSegment(kind: .window(id: 7), y: 400, minX: 500, maxX: 900)
        pair.run(120)
        XCTAssertTrue(pair.log.isEmpty)
    }

    func testTheBallGoesToAndFro() {
        for seed in 1...12 as ClosedRange<UInt64> {
            let pair = Pair(seed: seed)
            pair.duo.ask(for: .pass)
            var spots: [Duo.BallSpot] = []
            var kicks: [Double] = []
            while pair.time < 60, !pair.log.contains(where: { $0.cue == .ballAway }) {
                let had = pair.count(isKick)
                let before = pair.duo.ball
                pair.tick()
                if let ball = pair.duo.ball { spots.append(ball) }
                if pair.count(isKick) > had, let at = before?.x {
                    kicks.append(pair.time)
                    // It's at the foot of whoever kicks it, a third of the way into the kick.
                    guard case .kicked(let i)? = pair.log.last(where: { isKick($0.cue) })?.cue else { return XCTFail() }
                    let foot = pair.pets[i].x + (pair.pets[i].facingRight ? 1 : -1) * pair.pets[i].foot
                    XCTAssertEqual(at, foot, accuracy: 9, "seed \(seed)")
                    XCTAssertEqual(pair.time - pair.poses[i].since, 0.42, accuracy: 0.05, "seed \(seed)")
                    XCTAssertEqual(pair.poses[i].pose, .pass)
                }
            }
            XCTAssertTrue((4...8).contains(kicks.count), "seed \(seed): \(kicks.count) kicks")
            XCTAssertGreaterThanOrEqual(spots.map(\.height).min()!, 0)
            // It never jumps.
            for (a, b) in zip(spots, spots.dropFirst()) { XCTAssertLessThan(abs(b.x - a.x), 13, "seed \(seed)") }
            // They take turns.
            let who = pair.log.compactMap { if case .kicked(let i) = $0.cue { return i } else { return nil } }
            for (a, b) in zip(who, who.dropFirst()) { XCTAssertNotEqual(a, b) }
            pair.run(1)
            XCTAssertNil(pair.duo.ball)
            XCTAssertEqual(pair.pets.map(\.behavior), [.idle, .idle])
        }
    }

    func testTheyChaseEachOther() {
        for seed in 1...12 as ClosedRange<UInt64> {
            let pair = Pair(seed: seed)
            pair.duo.ask(for: .tag)
            pair.run(60) { pair.pets.allSatisfy { $0.behavior == .sit } }
            XCTAssertEqual(pair.pets.map(\.behavior), [.sit, .sit], "seed \(seed)")
            let tagged = pair.log.compactMap { if case .tagged(let i) = $0.cue { return i } else { return nil } }
            XCTAssertTrue((2...4).contains(tagged.count))
            for (a, b) in zip(tagged, tagged.dropFirst()) { XCTAssertNotEqual(a, b) }
            for case .go(_, let x, _, _, _) in pair.log.map(\.cue) { XCTAssertTrue(Pair.floor.contains(x: x)) }
        }
    }

    func testNoChasingOnAShortFloor() {
        let pair = Pair([60, 160])
        for i in 0...1 { pair.pets[i].floor = FloorSegment(kind: .window(id: 1), y: 300, minX: 0, maxX: 260) }
        pair.duo.ask(for: .tag)
        pair.run(40)
        XCTAssertFalse(pair.log.contains { if case .tagged = $0.cue { return true } else { return false } })
    }

    func testPickingOneUpLetsTheOtherOneGo() {
        for wait in stride(from: 0.5, to: 16, by: 0.9) {
            let pair = Pair()
            pair.duo.ask(for: .pass)
            pair.run(wait)
            pair.does(0, .dangle)
            pair.pets[0].isFree = false
            pair.pets[0].isAtEase = false
            pair.pets[0].floor = nil
            pair.tick()
            XCTAssertNotEqual(pair.pets[1].behavior, .together, "after \(wait)")
            XCTAssertNil(pair.duo.ball)
            XCTAssertFalse(pair.duo.isPlaying)
        }
    }

    func testOneTVForBoth() {
        let pair = Pair()
        pair.duo.ask(for: .watchTV)
        pair.run(20) { pair.pets.allSatisfy { $0.behavior == .watchTV } }
        XCTAssertEqual(pair.pets.map(\.behavior), [.watchTV, .watchTV])
        XCTAssertEqual(pair.pets[0].facingRight, pair.pets[1].facingRight)
        let guest = pair.duo.sharesTV(0) ? 0 : 1
        XCTAssertFalse(pair.duo.sharesTV(1 - guest))
        // It sits behind the one with the TV, not in front of the screen.
        let ahead: CGFloat = pair.pets[0].facingRight ? 1 : -1
        XCTAssertGreaterThan((pair.pets[1 - guest].x - pair.pets[guest].x) * ahead, 40)
        // The TV goes when its owner does.
        pair.does(1 - guest, .walk)
        pair.tick()
        XCTAssertEqual(pair.log.last?.cue, .part(guest))
        XCTAssertFalse(pair.duo.sharesTV(guest))
    }

    /// Tired of the show, you pick something else in the menu: they get up for it.
    func testSomethingElseThanTV() {
        for scene in [Duo.Scene.tag, .nuzzle, .read] {
            let pair = Pair()
            pair.duo.ask(for: .watchTV)
            pair.run(20) { pair.pets.allSatisfy { $0.behavior == .watchTV } }
            pair.run(3)
            pair.duo.ask(for: scene)
            pair.tick()
            XCTAssertTrue(pair.duo.isPlaying, scene.rawValue)
            XCTAssertTrue(pair.duo.doing.hasPrefix(scene.rawValue), pair.duo.doing)
            pair.run(3)
            XCTAssertFalse(pair.pets.contains { $0.behavior == .watchTV })
            XCTAssertFalse(pair.duo.sharesTV(0) || pair.duo.sharesTV(1))
        }
    }

    /// At home by the edge of the screen there's no room behind the one with the TV, so they shift a little.
    func testOneTVByTheEdgeOfTheScreenToo() {
        let pair = Pair([1380, 700])
        pair.run(1)
        pair.pets[0].facingRight = false
        pair.does(0, .watchTV)
        pair.run(0.2)
        pair.does(1, .watchTV)
        pair.run(20)
        XCTAssertEqual(pair.pets.map(\.behavior), [.watchTV, .watchTV])
        XCTAssertNotEqual(pair.duo.sharesTV(0), pair.duo.sharesTV(1))
        XCTAssertTrue(pair.pets.allSatisfy { $0.x > 1300 && $0.x <= 1400 }, "\(pair.pets.map(\.x))")
    }

    func testNoSecondTV() {
        let pair = Pair()
        pair.run(1)
        pair.does(0, .watchTV)
        pair.run(0.2)
        pair.does(1, .watchTV)
        pair.run(12)
        XCTAssertEqual(pair.pets.map(\.behavior), [.watchTV, .watchTV])
        XCTAssertTrue(pair.duo.sharesTV(1))
        XCTAssertLessThan(pair.pets[1].x, pair.pets[0].x)
    }

    func testItComesAndSitsWithTheOtherOne() {
        var joined = 0
        for seed in 1...40 as ClosedRange<UInt64> {
            let pair = Pair(seed: seed)
            pair.run(1)
            pair.does(0, .read)
            pair.run(20)
            guard pair.pets[1].behavior == .read else { continue }
            joined += 1
            XCTAssertEqual(pair.pets[0].x, 300, "the one that was reading stays put")
            XCTAssertEqual(pair.pets[1].x, 360)
            XCTAssertFalse(pair.pets[1].facingRight, "it looks at the other one")
        }
        XCTAssertTrue((15...37).contains(joined), "\(joined) of 40")
    }

    func testItWantsSomeOfThatToo() {
        var came = 0
        for seed in 1...30 as ClosedRange<UInt64> {
            let pair = Pair(seed: seed)
            pair.run(1)
            pair.duo.petted(0)
            pair.run(8)
            guard pair.log.contains(where: { $0.cue == .say(1, mood: "meToo") }) else { continue }
            came += 1
            XCTAssertLessThan(abs(pair.pets[1].x - pair.pets[0].x), 90)
            // Not every time you do it.
            let before = pair.log.count
            pair.does(1, .idle)
            pair.duo.petted(0)
            pair.run(0.5)
            XCTAssertEqual(pair.log.count, before)
        }
        XCTAssertTrue((8...27).contains(came), "\(came) of 30")
    }

    func testItMakesRoom() {
        let pair = Pair([500, 510])
        pair.setting.scenes = []
        pair.run(3)
        XCTAssertGreaterThan(abs(pair.pets[0].x - pair.pets[1].x), 90)
        XCTAssertEqual(pair.log.count, 1)
    }

    func testAskedForWithOneUpOnAWindowTheyMeetOnTheFloor() {
        let pair = Pair()
        pair.pets[1].floor = FloorSegment(kind: .window(id: 7), y: 400, minX: 500, maxX: 900)
        pair.duo.ask(for: .nuzzle)
        pair.run(2)
        XCTAssertEqual(pair.pets.map(\.behavior), [.goHome, .goHome])
        pair.pets[1].floor = Pair.floor
        pair.run(20)
        XCTAssertTrue(pair.log.contains { $0.cue == .hearts })
    }

    /// Hours of it: nobody is ever left standing, and it isn't one thing after the other.
    func testADayTogether() {
        var seen: Set<String> = []
        for seed in 1...6 as ClosedRange<UInt64> {
            let pair = Pair(seed: seed)
            var stuck = 0.0
            for _ in 0..<(3 * 3600 * 10) {
                pair.tick(0.1)
                stuck = pair.pets.contains { $0.behavior == .together } ? stuck + 0.1 : 0
                XCTAssertLessThan(stuck, 60)
                if stuck > 60 { return }
                for i in 0...1 where [.sit, .greet, .goHome].contains(pair.pets[i].behavior) { pair.does(i, .idle) }
                for i in 0...1 where Duo.Scene.allCases.contains(where: { $0.hobby == pair.pets[i].behavior }) && Int(pair.time) % 200 == 0 {
                    pair.does(i, .idle)
                }
                seen.insert(pair.duo.doing.components(separatedBy: " ")[0])
            }
            let gatherings = pair.count { if case .go(0, _, _, false, _) = $0 { return true } else { return false } }
            XCTAssertLessThan(gatherings, 140, "in three hours")
            XCTAssertGreaterThan(gatherings, 15)
        }
        for scene in Duo.Scene.allCases where scene != .nap { XCTAssertTrue(seen.contains(scene.rawValue), "never did \(scene)") }
    }
}
