import XCTest
@testable import CorgiCore

final class HearingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 0)

    private func after(_ seconds: Range<Int>, mic: Bool = false, music: Bool = false, _ h: Hearing = Hearing()) -> Hearing {
        var h = h
        for s in seconds { h.hear(mic: mic, music: music, at: t0 + TimeInterval(s)) }
        return h
    }

    func testDictatingIsntACallButAMicrophoneThatStaysOpenIs() {
        XCTAssertEqual(Hearing().voice, .quiet)
        XCTAssertEqual(after(0..<1, mic: true).voice, .talking)
        XCTAssertEqual(after(0..<42, mic: true).voice, .talking)
        let call = after(0..<60, mic: true)
        XCTAssertEqual(call.voice, .call)
        XCTAssertEqual(after(60..<61, call).voice, .quiet)
        // Each sentence is a new one.
        XCTAssertEqual(after(62..<70, mic: true, after(60..<61, call)).voice, .talking)
    }

    func testAnAppThatNeverLetsGoOfTheMicrophoneIsNeither() {
        var h = after(0..<60, mic: true)
        h.hear(mic: true, music: false, at: t0 + 5 * 3600)
        XCTAssertEqual(h.voice, .quiet)
    }

    func testMusicCountsOnceItStaysOnAndAGapBetweenSongsDoesnt() {
        XCTAssertFalse(after(0..<3, music: true).musicOn)
        let on = after(0..<6, music: true)
        XCTAssertTrue(on.musicOn)
        let next = after(9..<12, music: true, after(6..<9, on))
        XCTAssertTrue(next.musicOn)
        XCTAssertTrue(after(12..<15, next).musicOn)
        XCTAssertFalse(after(12..<18, next).musicOn)
    }

    func testOnlyMusicPlayersPlayMusic() {
        XCTAssertTrue(Hearing.isMusicPlayer("com.spotify.client"))
        XCTAssertTrue(Hearing.isMusicPlayer("com.spotify.client.helper"))
        XCTAssertTrue(Hearing.isMusicPlayer("com.apple.Music"))
        XCTAssertFalse(Hearing.isMusicPlayer("com.google.Chrome.helper"))
        XCTAssertFalse(Hearing.isMusicPlayer("us.zoom.xos"))
    }
}
