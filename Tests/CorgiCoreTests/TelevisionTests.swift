import XCTest
@testable import CorgiCore

final class TelevisionTests: XCTestCase {
    private func television(_ shows: [String: TimeInterval] = ["a": 3, "b": 4, "c": 2]) -> Television {
        let tv = Television(rng: SeededRandom(seed: 5))
        tv.shows = shows
        return tv
    }

    private func name(_ tv: Television) -> String? { if case .show(let n, _)? = tv.picture { return n } else { return nil } }

    func testItStartsWithAShowAndThenGoesOnWithWhatIsAlwaysOn() {
        let tv = television(["a": 3])
        XCTAssertNil(tv.picture, "it's off")
        tv.turn(on: true)
        XCTAssertEqual(tv.picture, .show("a", at: 0))
        tv.advance(1)
        XCTAssertEqual(tv.picture, .show("a", at: 1))
        tv.advance(2)
        XCTAssertNil(tv.picture)
        var seconds = 0.0
        while tv.picture == nil, seconds < 300 { tv.advance(0.5); seconds += 0.5 }
        XCTAssertTrue(Television.pause.contains(seconds), "\(seconds)")
        tv.turn(on: false)
        XCTAssertNil(tv.picture)
    }

    func testEveryShowHasItsTurnAndNoneComesTwiceRunning() {
        let tv = television()
        tv.turn(on: true)
        var seen = [name(tv)!]
        for _ in 0..<29 {
            tv.zap()
            XCTAssertEqual(tv.picture, .snow)
            tv.advance(Television.snowing)
            seen.append(name(tv)!)
        }
        for i in stride(from: 0, to: 30, by: 3) { XCTAssertEqual(Set(seen[i..<i + 3]), ["a", "b", "c"]) }
        for (one, next) in zip(seen, seen.dropFirst()) { XCTAssertNotEqual(one, next) }
    }

    func testWithoutShowsZappingIsABitOfSnow() {
        let tv = television([:])
        tv.zap()
        XCTAssertNil(tv.picture, "not while it's off")
        tv.turn(on: true)
        XCTAssertNil(tv.picture)
        tv.zap()
        XCTAssertEqual(tv.picture, .snow)
        tv.advance(1)
        XCTAssertNil(tv.picture)
        tv.shows = ["late": 2]
        tv.advance(0.1)
        XCTAssertEqual(tv.picture, .show("late", at: 0), "one that's only just been loaded")
    }

    func testAShowThatIsGoneStops() {
        let tv = television(["a": 100])
        tv.turn(on: true)
        tv.shows = [:]
        XCTAssertNil(tv.picture)
    }

    func testTheScreenFollowsItsSlantedFrame() throws {
        let s = try XCTUnwrap(ScreenShape(.init(corners: [[258, 162], [386, 154], [386, 244], [258, 238]])))
        XCTAssertEqual([s.columns, s.rows], [64, 45])
        func rows(_ column: Int) -> [Int] { let r = (0..<45).filter { s.shows(column: column, row: $0) }; return [r.first!, r.last!] }
        XCTAssertEqual(rows(0), [4, 41])            // canvas rows 162 to 238
        XCTAssertEqual(rows(8), [3, 41])
        XCTAssertEqual(rows(32), [2, 43])
        XCTAssertEqual(rows(63), [0, 44])
        XCTAssertFalse(s.shows(column: 64, row: 10))
        for bad in [[], [[0, 0], [10, 0], [10, 10]], [[0, 0], [0, 0], [0, 10], [0, 10]], [[0, 0], [.nan, 0], [9, 9], [0, 9]]] as [[[Double]]] {
            XCTAssertNil(ScreenShape(.init(corners: bad)))
        }
    }

    func testBothPacksSayWhereTheirScreenIs() throws {
        let packs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/Packs")
        for pack in ["SheepPack", "CorgiPack"] {
            let m = try AnimationManifest.load(from: packs.appendingPathComponent(pack + "/manifest.json"))
            let screen = try XCTUnwrap(m.states["watch"]?.screen, pack)
            XCTAssertNotNil(ScreenShape(screen), pack)
            XCTAssertNotNil(screen.on, pack)
        }
    }
}
