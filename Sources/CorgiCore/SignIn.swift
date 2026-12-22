import Foundation

/// Which sign-in to keep an eye on (`signin.json` in the app's data folder). Only there if you set it up.
public struct SignInConfig: Codable, Equatable {
    /// What the pet calls it.
    public var name: String
    /// The short-lived SSH certificate that signing in gives you, like `~/.ssh/id_ed25519-cert.pub`. It's the public
    /// half and holds no secret; the pet reads nothing else.
    public var certificate: String
    /// Minutes before the end for the first reminder and the last one.
    public var minutes: [Int]?

    public init(name: String, certificate: String, minutes: [Int]? = nil) {
        self.name = name
        self.certificate = certificate
        self.minutes = minutes
    }

    public static func load(from directory: URL) -> SignInConfig? {
        (try? Data(contentsOf: directory.appendingPathComponent("signin.json")))
            .flatMap { try? JSONDecoder().decode(SignInConfig.self, from: $0) }
    }

    /// When the certificate stops working. Nil when it isn't there, isn't a certificate or never ends.
    public func expiry(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Date? {
        let url = certificate.hasPrefix("~/") ? home.appendingPathComponent(String(certificate.dropFirst(2)))
            : URL(fileURLWithPath: certificate)
        return (try? String(contentsOf: url, encoding: .utf8)).flatMap(SSHCertificate.expiry(of:))
    }
}

/// Reads the end date out of an OpenSSH certificate (the PROTOCOL.certkeys format).
public enum SSHCertificate {
    public static func expiry(of text: String) -> Date? {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count >= 2, let blob = Data(base64Encoded: String(words[1])) else { return nil }
        let kind = String(words[0])
        guard let keyFields = keyFields(of: kind) else { return nil }
        var r = Reader(bytes: Array(blob))
        guard r.string() == Array(kind.utf8) else { return nil }
        // A nonce and the key itself, then: serial, type, key id, who it's for, valid from, valid until.
        for _ in 0..<(1 + keyFields) { guard r.string() != nil else { return nil } }
        guard r.number(8) != nil, r.number(4) != nil, r.string() != nil, r.string() != nil,
              r.number(8) != nil, let end = r.number(8), end != .max else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(end))
    }

    private static func keyFields(of kind: String) -> Int? {
        switch kind {
        case "ssh-ed25519-cert-v01@openssh.com": return 1
        case "ssh-rsa-cert-v01@openssh.com", "sk-ssh-ed25519-cert-v01@openssh.com": return 2
        case "sk-ecdsa-sha2-nistp256-cert-v01@openssh.com": return 3
        default: return kind.hasPrefix("ecdsa-sha2-nistp") && kind.hasSuffix("-cert-v01@openssh.com") ? 2 : nil
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        mutating func number(_ size: Int) -> UInt64? {
            guard bytes.count - at >= size else { return nil }
            defer { at += size }
            return bytes[at..<at + size].reduce(0) { $0 << 8 | UInt64($1) }
        }

        mutating func string() -> [UInt8]? {
            guard let n = number(4), n <= UInt64(bytes.count - at) else { return nil }
            defer { at += Int(n) }
            return Array(bytes[at..<at + Int(n)])
        }
    }
}

/// When to say that a sign-in is about to end: once ahead of time, once more when it's close, and once if it's over.
public struct SignInReminder: Equatable {
    public enum Stage: Int, Comparable {
        case soon, last, over
        public static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    public var soon: TimeInterval = 30 * 60
    public var last: TimeInterval = 10 * 60
    /// Over for longer than this it's old news (a weekend, say).
    public var oldNews: TimeInterval = 12 * 3600

    public private(set) var expires: Date?
    private var told: Stage?

    public init() {}

    /// What the certificate says now. A new end date means you've signed in again, so it starts over.
    public mutating func see(expires: Date?) {
        guard expires != self.expires else { return }
        self.expires = expires
        told = nil
    }

    public mutating func setMinutes(_ minutes: [Int]?) {
        let given = (minutes ?? [30, 10]).filter { $0 > 0 }.sorted(by: >)
        soon = TimeInterval((given.first ?? 30) * 60)
        last = TimeInterval((given.count > 1 ? given[1] : 0) * 60)
    }

    public func stage(at now: Date) -> Stage? {
        guard let left = expires?.timeIntervalSince(now), left > -oldNews else { return nil }
        return left <= 0 ? .over : left <= last ? .last : left <= soon ? .soon : nil
    }

    /// What it hasn't told you yet. Only the latest: with five minutes left, the half-hour warning is no use.
    public func due(at now: Date) -> Stage? {
        guard let stage = stage(at: now), told.map({ stage > $0 }) ?? true else { return nil }
        return stage
    }

    /// You've heard it. Acting it out ahead of time (the debug replay) doesn't count, or the real one would be skipped.
    public mutating func tell(_ stage: Stage, at now: Date) {
        guard let real = self.stage(at: now) else { return }
        told = max(told ?? .soon, min(stage, real))
    }

    /// "12 min" or "3 h": rounded up, so it never says 0 while there's time left.
    public static func words(for left: TimeInterval) -> String {
        let minutes = max(1, Int((left / 60).rounded(.up)))
        return minutes < 100 ? "\(minutes) min" : "\(Int((left / 3600).rounded())) h"
    }

    /// The category in messages.json for each stage. `{name}` and `{time}` in its lines are filled in.
    public static func mood(for stage: Stage) -> String {
        switch stage {
        case .soon: return "signInSoon"
        case .last: return "signInLast"
        case .over: return "signInOver"
        }
    }
}
