import XCTest
@testable import CorgiCore

final class LifeTests: XCTestCase {
    private let spec = LifeSpec(rest: [0.2, 1.5], pace: [0.9, 1.15], acts: [
        "blink": ActSpec(folder: "blink", every: [3, 8]),
        "ear": ActSpec(folder: "ear", every: [12, 30]),
        "lookLeft": ActSpec(folder: "l", every: [15, 40], toward: .left),
        "lookRight": ActSpec(folder: "r", every: [15, 40], toward: .right),
    ])
    private let breath = Reel(pictures: Array(0..<72), frameTime: 1.0 / 24)

    /// Plays `seconds` of the pose, with acts of half a second, and returns every beat with when it began.
    private func play(_ life: Life, for seconds: TimeInterval, ready: (String) -> Bool = { _ in true }) -> [(at: TimeInterval, beat: Life.Beat)] {
        var beats: [(at: TimeInterval, beat: Life.Beat)] = [], t = 0.0
        while t < seconds {
            let beat = life.next(isReady: ready), length: TimeInterval
            switch beat {
            case .round: length = life.round(of: breath).duration
            case .rest(let s): length = s
            case .act: length = 0.5
            }
            beats.append((t, beat))
            life.advance(length)
            t += length
        }
        return beats
    }

    func testAnHourOfStandingAround() {
        let beats = play(Life(spec, rng: SeededRandom(seed: 4)), for: 3600)
        func times(_ name: String) -> [TimeInterval] { beats.filter { $0.beat == .act(name) }.map(\.at) }
        // A blink every few seconds, an ear flick now and then, and never on a beat you could tap along to.
        let blinks = times("blink"), gaps = zip(blinks.dropFirst(), blinks).map { $0 - $1 }
        XCTAssertTrue((300...900).contains(blinks.count), "\(blinks.count) blinks")
        XCTAssertGreaterThan((gaps.max() ?? 0) - (gaps.min() ?? 0), 3)
        XCTAssertTrue((90...260).contains(times("ear").count), "\(times("ear").count) ear flicks")
        // Every breath is followed by a stillness.
        for (a, b) in zip(beats, beats.dropFirst()) where a.beat == .round {
            guard case .rest = b.beat else { return XCTFail("\(b.beat) straight after a breath") }
        }
    }

    func testRoundsVaryALittle() {
        let life = Life(spec, rng: SeededRandom(seed: 1))
        let lengths = (0..<50).map { _ in life.round(of: breath).duration }
        XCTAssertGreaterThanOrEqual(lengths.min() ?? 0, breath.duration * 0.9 - 1e-9)
        XCTAssertLessThanOrEqual(lengths.max() ?? 9, breath.duration * 1.15 + 1e-9)
        XCTAssertGreaterThan(Set(lengths.map { Int($0 * 100) }).count, 10)
    }

    func testItLooksAtYouWhenYouComeByButNotAgainAndAgain() {
        let life = Life(spec, rng: SeededRandom(seed: 2))
        XCTAssertEqual(life.next(), .round)
        life.notice(.right)
        XCTAssertEqual(life.noticed, "lookRight")
        XCTAssertEqual(life.upcoming, "lookRight")
        XCTAssertEqual(life.next(), .act("lookRight"))
        life.advance(1)
        life.notice(.left)
        XCTAssertNil(life.noticed)
        life.advance(30)
        life.notice(.left)
        XCTAssertEqual(life.noticed, "lookLeft")
    }

    func testAnActThatIsntLoadedWaits() {
        let beats = play(Life(spec, rng: SeededRandom(seed: 3)), for: 200) { $0 == "ear" }
        XCTAssertFalse(beats.contains { $0.beat == .act("blink") })
        XCTAssertTrue(beats.contains { $0.beat == .act("ear") })
    }

    /// Nodding to music has a beat: no stillness, no slower rounds, acts as long as they're drawn.
    func testAPoseWithABeatKeepsIt() {
        let life = Life(LifeSpec(acts: ["sway": ActSpec(folder: "s", every: [5, 9])]), rng: SeededRandom(seed: 5))
        let beats = play(life, for: 120)
        XCTAssertFalse(beats.contains { if case .rest = $0.beat { return true } else { return false } })
        XCTAssertTrue(beats.contains { $0.beat == .act("sway") })
        let held = Reel(pictures: [0, 1, 1, 1, 1, 1, 0], frameTime: 0.1)
        XCTAssertEqual(life.act(held), held)
        XCTAssertEqual(life.round(of: held), held)
    }

    func testABreathGoesInQuickerThanOutAndEndsWhereItBegan() {
        let lungs = stride(from: 0.0, through: 1, by: 0.01).map(LifeSpec.lungs)
        XCTAssertEqual(lungs.first, 0)
        XCTAssertEqual(lungs.last, 0)
        XCTAssertEqual(lungs.max()!, 1, accuracy: 0.001)
        XCTAssertLessThan(lungs.firstIndex(of: lungs.max()!)!, 40)
        // No jump anywhere, so the chest never twitches.
        XCTAssertLessThan(zip(lungs, lungs.dropFirst()).map { abs($0 - $1) }.max()!, 0.06)
    }

    func testNotesFloatUpAtNoFixedTime() {
        var rng = SeededRandom(seed: 9)
        let notes = PuffSpec(from: [[10, 20]], pictures: ["note.png"], every: [0.5, 1.2])
        let waits = (0..<20).compactMap { _ in notes.wait(using: &rng) }
        XCTAssertEqual(waits.count, 20)
        XCTAssertTrue(waits.allSatisfy { (0.5...1.2).contains($0) })
        XCTAssertGreaterThan(Set(waits).count, 15)
        // A sleeper only says where its Zzz come from; a gap that makes no sense sends up nothing.
        XCTAssertNil(PuffSpec(from: [[10, 20]]).wait(using: &rng))
        XCTAssertNil(PuffSpec(from: [[10, 20]], pictures: ["note.png"], every: [3, 1]).wait(using: &rng))
    }

    func testAPoseWithNothingToDoJustRepeats() {
        let life = Life(LifeSpec())
        XCTAssertEqual((0..<5).map { _ in life.next() }, Array(repeating: .round, count: 5))
        XCTAssertNil(life.upcoming)
    }
}
