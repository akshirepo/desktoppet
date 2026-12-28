#if canImport(AppKit)
import CorgiCore
import XCTest
@testable import DesktopPet

final class CallDetectorTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 0)

    func testAMicrophoneInUseIsACall() {
        let calls = CallDetector(log: { _ in })
        XCTAssertFalse(calls.inCall)
        calls.update(mic: true, now: t0)
        XCTAssertTrue(calls.inCall)
        calls.update(mic: true, now: t0.addingTimeInterval(3600))
        XCTAssertTrue(calls.inCall)
        calls.update(mic: false, now: t0.addingTimeInterval(3603))
        XCTAssertFalse(calls.inCall)
    }

    func testAnAppThatNeverLetsGoOfTheMicrophoneIsNot() {
        let calls = CallDetector(log: { _ in })
        calls.update(mic: true, now: t0)
        calls.update(mic: true, now: t0.addingTimeInterval(5 * 3600))
        XCTAssertFalse(calls.inCall)
        calls.update(mic: false, now: t0.addingTimeInterval(6 * 3600))
        calls.update(mic: true, now: t0.addingTimeInterval(6 * 3600 + 3))
        XCTAssertTrue(calls.inCall)
    }

    func testAskingCoreAudioIsQuick() {
        _ = CallDetector.isMicrophoneInUse()       // the first time connects to the audio server
        let start = Date()
        let inUse = CallDetector.isMicrophoneInUse()
        print("MEASURE microphone in use: \(inUse), asking took \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
}
#endif
