#if canImport(AppKit)
import CorgiCore
import XCTest
@testable import DesktopPet

final class SoundWatchTests: XCTestCase {
    func testOnlyCallsAndMusicGoInTheLog() {
        var log: [String] = []
        let watch = SoundWatch(log: { log.append($0) }), t0 = Date(timeIntervalSince1970: 0)
        for s in 0..<6 { watch.update(mic: true, at: t0.addingTimeInterval(Double(s))) }
        XCTAssertTrue(watch.isTalking)
        watch.update(mic: false, at: t0.addingTimeInterval(6))
        XCTAssertEqual(log, [])
        for s in 10..<80 { watch.update(mic: true, at: t0.addingTimeInterval(Double(s))) }
        XCTAssertTrue(watch.inCall)
        watch.update(mic: false, at: t0.addingTimeInterval(80))
        XCTAssertEqual(log, ["in a call: keeping quiet", "the call is over"])
    }

    func testAskingCoreAudioIsQuick() {
        _ = SoundWatch.look()       // the first time connects to the audio server
        let start = Date()
        var last = (mic: false, music: false)
        for _ in 0..<10 { last = SoundWatch.look() }
        let ms = Date().timeIntervalSince(start) * 100
        print("MEASURE microphone in use: \(last.mic), music: \(last.music), asking took \(String(format: "%.2f", ms)) ms")
        XCTAssertLessThan(ms, 200)
    }
}
#endif
