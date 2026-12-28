import Foundation

/// What it makes of the sound on this Mac: whether some app has a microphone open, and whether your music is on. It
/// never knows what's said or played.
public struct Hearing: Equatable {
    public enum Voice: Equatable {
        case quiet
        /// The microphone has just been opened: you're dictating something, or a call is starting.
        case talking
        case call
    }

    /// A microphone open longer than this is a call. Dictating a message is over sooner.
    public static let longestTalk: TimeInterval = 45
    /// One left open this long isn't a call either, it's an app that never lets go of it.
    public static let longestCall: TimeInterval = 4 * 3600
    /// It takes this long to be sure that music is on, or off: a pause between two songs is neither.
    public static let sure: TimeInterval = 4
    /// Apps that play music and little else. A browser could be playing anything.
    private static let players = ["com.apple.Music", "com.spotify.client", "com.tidal.desktop", "com.deezer.deezer-desktop"]

    public static func isMusicPlayer(_ bundleID: String) -> Bool { players.contains { bundleID.hasPrefix($0) } }

    public private(set) var voice = Voice.quiet
    public private(set) var musicOn = false
    private var micSince: Date?
    /// Since when the players have been saying something else than `musicOn`.
    private var turnedAt: Date?

    public init() {}

    public mutating func hear(mic: Bool, music: Bool, at now: Date) {
        micSince = mic ? micSince ?? now : nil
        let open = micSince.map { now.timeIntervalSince($0) } ?? .infinity
        voice = open < Self.longestTalk ? .talking : open < Self.longestCall ? .call : .quiet
        guard music != musicOn else {
            turnedAt = nil
            return
        }
        turnedAt = turnedAt ?? now
        if let turnedAt, now.timeIntervalSince(turnedAt) >= Self.sure {
            musicOn = music
            self.turnedAt = nil
        }
    }
}
