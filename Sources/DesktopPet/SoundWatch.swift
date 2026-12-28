#if canImport(AppKit)
import CoreAudio
import CorgiCore
import Foundation

/// Asks CoreAudio which apps are listening to a microphone or playing music (see `Hearing`). It says so without asking
/// for permission, and nothing is heard. Asking can take a while, so it happens off the main thread.
final class SoundWatch {
    private(set) var hearing = Hearing()
    var inCall: Bool { hearing.voice == .call }
    var isTalking: Bool { hearing.voice == .talking }

    private let queue = DispatchQueue(label: "local.desktoppet.sounds", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let log: (String) -> Void

    init(log: @escaping (String) -> Void = TransitionLog.append) { self.log = log }

    deinit { timer?.cancel() }

    /// Often enough to look up while you're still saying your first words.
    func start(every seconds: Double = 1) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: seconds, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in
            let now = Self.look()
            DispatchQueue.main.async { self?.update(mic: now.mic, music: now.music, at: Date()) }
        }
        t.resume()
        timer = t
    }

    /// Debug: what to hear besides what there is, and until when.
    private var pretended: (mic: Bool, music: Bool, until: Date)?
    func pretend(mic: Bool = false, music: Bool = false, for seconds: TimeInterval) {
        pretended = (mic, music, Date().addingTimeInterval(seconds))
    }

    func update(mic: Bool, music: Bool = false, at now: Date) {
        var mic = mic, music = music
        if let p = pretended {
            if now < p.until { (mic, music) = (mic || p.mic, music || p.music) } else { pretended = nil }
        }
        let before = hearing
        hearing.hear(mic: mic, music: music, at: now)
        if hearing.voice == .call, before.voice != .call { log("in a call: keeping quiet") }
        if hearing.voice != .call, before.voice == .call { log("the call is over") }
        if hearing.musicOn != before.musicOn { log(hearing.musicOn ? "your music is on" : "your music is off") }
    }

    static func look() -> (mic: Bool, music: Bool) {
        var mic = false, music = false
        for p in processes() {
            if !mic, value(of: kAudioProcessPropertyIsRunningInput, on: p) == 1, !isListeningForSiri(p) { mic = true }
            if !music, value(of: kAudioProcessPropertyIsRunningOutput, on: p) == 1,
               let id = bundleID(of: p), Hearing.isMusicPlayer(id) { music = true }
        }
        return (mic, music)
    }

    /// "Hey Siri" listens all day.
    private static func isListeningForSiri(_ process: AudioObjectID) -> Bool {
        guard let id = bundleID(of: process) else { return false }
        return ["com.apple.CoreSpeech", "com.apple.corespeechd", "com.apple.siri"].contains { id.hasPrefix($0) }
    }

    private static func bundleID(of process: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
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
