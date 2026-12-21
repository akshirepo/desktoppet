#if canImport(AppKit)
import CoreAudio
import Foundation

/// Notices that you're in a call: some app is listening to a microphone. CoreAudio says which apps are, without
/// asking for permission and without hearing anything. Asking can take a while, so it happens off the main thread.
final class CallDetector {
    private(set) var inCall = false
    /// A microphone left open this long isn't a call, it's an app that never lets go of it.
    static let longestCall: TimeInterval = 4 * 3600

    private let queue = DispatchQueue(label: "local.desktoppet.calls", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var micSince: Date?
    private let log: (String) -> Void

    init(log: @escaping (String) -> Void = TransitionLog.append) { self.log = log }

    deinit { timer?.cancel() }

    func start(every seconds: Double = 3) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: seconds, leeway: .seconds(1))
        t.setEventHandler { [weak self] in
            let mic = Self.isMicrophoneInUse()
            DispatchQueue.main.async { self?.update(mic: mic, now: Date()) }
        }
        t.resume()
        timer = t
    }

    func update(mic: Bool, now: Date) {
        micSince = mic ? micSince ?? now : nil
        let call = micSince.map { now.timeIntervalSince($0) < Self.longestCall } ?? false
        guard call != inCall else { return }
        inCall = call
        log(call ? "microphone in use: keeping quiet" : "microphone free again")
    }

    static func isMicrophoneInUse() -> Bool {
        processes().contains { value(of: kAudioProcessPropertyIsRunningInput, on: $0) == 1 && !isListeningForSiri($0) }
    }

    /// "Hey Siri" listens all day.
    private static func isListeningForSiri(_ process: AudioObjectID) -> Bool {
        var address = address(kAudioProcessPropertyBundleID)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr,
              let id = name?.takeRetainedValue() as String? else { return false }
        return ["com.apple.CoreSpeech", "com.apple.corespeechd", "com.apple.siri"].contains { id.hasPrefix($0) }
    }

    private static func processes() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func value(of selector: AudioObjectPropertySelector, on object: AudioObjectID) -> UInt32? {
        var address = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
#endif
