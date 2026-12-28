import Foundation

public enum Character: String, Codable, CaseIterable {
    case corgi, sheep

    public var displayName: String {
        switch self {
        case .corgi: return "Corgi"
        case .sheep: return "Sheep"
        }
    }

    public var packFolderName: String {
        switch self {
        case .corgi: return "CorgiPack"
        case .sheep: return "SheepPack"
        }
    }

    /// The one to keep it company.
    public var friend: Character { self == .corgi ? .sheep : .corgi }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Character(rawValue: raw) ?? .corgi
    }
}

public struct PetProfile: Codable, Equatable {
    public static let defaultName = "Corgi"
    public static let maxNameLength = 20

    /// Each pet's own name, keyed by character. Missing means its default (the character's display name).
    public private(set) var names: [String: String] = [:]
    /// Pets that have already been asked for a name.
    public private(set) var askedNames: Set<String> = []
    public var soundsOn: Bool
    /// The pet that's out. With both of them out, the one that leads: it's the one that tells you things.
    public var character: Character
    /// The other one is out as well.
    public var both = false
    /// Start the app when you log in. Re-applied on every launch so rebuilt or moved apps stay registered.
    public var launchAtLogin = false
    /// Now and then, come to the cursor and ask for food, a bath, play or a nap when a need is low.
    public var askForCare = true
    /// Say when the sign-in set up in `signin.json` is about to end.
    public var signInReminder = true
    /// How its speech bubbles look. Both pets use the same.
    public var bubbles = BubbleStyle()
    /// The focus timer that's running, so a restart doesn't lose it.
    public var focus: Focus?

    public init(name: String? = nil, soundsOn: Bool = false, askedForName: Bool = false,
                character: Character = .corgi) {
        self.soundsOn = soundsOn
        self.character = character
        if let name { names[character.rawValue] = name }
        if askedForName { askedNames.insert(character.rawValue) }
    }

    public static let `default` = PetProfile()

    /// The pets on your screen, the leading one first.
    public var out: [Character] {
        get { both ? [character, character.friend] : [character] }
        set {
            guard let first = newValue.first else { return }
            character = first
            both = newValue.count > 1
        }
    }

    public func name(of pet: Character) -> String { names[pet.rawValue] ?? pet.displayName }

    /// Whether you've been asked to name that pet yet.
    public func askedForName(of pet: Character) -> Bool { askedNames.contains(pet.rawValue) }
    public mutating func askedForName(of pet: Character, _ asked: Bool) {
        if asked { askedNames.insert(pet.rawValue) } else { askedNames.remove(pet.rawValue) }
    }

    /// The leading pet's.
    public var name: String { name(of: character) }
    public var askedForName: Bool {
        get { askedForName(of: character) }
        set { askedForName(of: character, newValue) }
    }

    private enum CodingKeys: String, CodingKey { case names, askedNames, soundsOn, character, both, launchAtLogin, askForCare, signInReminder, bubbles, focus, name, askedForName }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        soundsOn = try c.decodeIfPresent(Bool.self, forKey: .soundsOn) ?? false
        character = (try? c.decodeIfPresent(Character.self, forKey: .character)) ?? .corgi
        both = (try? c.decodeIfPresent(Bool.self, forKey: .both)) ?? false
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? false
        askForCare = (try? c.decodeIfPresent(Bool.self, forKey: .askForCare)) ?? true
        signInReminder = (try? c.decodeIfPresent(Bool.self, forKey: .signInReminder)) ?? true
        bubbles = (try? c.decodeIfPresent(BubbleStyle.self, forKey: .bubbles)) ?? BubbleStyle()
        focus = try? c.decodeIfPresent(Focus.self, forKey: .focus)
        let stored = (try? c.decodeIfPresent([String: String].self, forKey: .names)) ?? [:]
        for (key, value) in stored {
            guard let pet = Character(rawValue: key) else { continue }
            names[key] = PetProfile.sanitizedName(value, keeping: pet.displayName)
        }
        askedNames = Set((try? c.decodeIfPresent([String].self, forKey: .askedNames)) ?? [])
        // Older versions had one name and one prompt flag; they belong to the pet that was active then.
        if let legacy = try c.decodeIfPresent(String.self, forKey: .name), names[character.rawValue] == nil {
            names[character.rawValue] = PetProfile.sanitizedName(legacy, keeping: character.displayName)
        }
        if (try c.decodeIfPresent(Bool.self, forKey: .askedForName)) == true { askedNames.insert(character.rawValue) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(names, forKey: .names)
        try c.encode(askedNames.sorted(), forKey: .askedNames)
        try c.encode(soundsOn, forKey: .soundsOn)
        try c.encode(character, forKey: .character)
        try c.encode(both, forKey: .both)
        try c.encode(launchAtLogin, forKey: .launchAtLogin)
        try c.encode(askForCare, forKey: .askForCare)
        try c.encode(signInReminder, forKey: .signInReminder)
        try c.encode(bubbles, forKey: .bubbles)
        try c.encodeIfPresent(focus, forKey: .focus)
    }

    /// Trims whitespace and caps at 20 characters. Empty input keeps `old`.
    public static func sanitizedName(_ input: String, keeping old: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let capped = String(trimmed.prefix(maxNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        return capped.isEmpty ? old : capped
    }

    public mutating func rename(_ pet: Character, to input: String) {
        names[pet.rawValue] = PetProfile.sanitizedName(input, keeping: name(of: pet))
    }
}

public final class ProfileStore {
    public let directory: URL
    public var fileURL: URL { directory.appendingPathComponent("profile.json") }
    public var backupURL: URL { directory.appendingPathComponent("profile.corrupt.json") }

    public init(directory: URL = StateStore.defaultDirectory) {
        self.directory = directory
    }

    /// Missing file gives defaults. A corrupt file is moved to profile.corrupt.json and defaults are returned.
    public func load() -> PetProfile {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return PetProfile() }
        do {
            return try JSONDecoder().decode(PetProfile.self, from: Data(contentsOf: fileURL))
        } catch {
            try? fm.removeItem(at: backupURL)
            try? fm.moveItem(at: fileURL, to: backupURL)
            return PetProfile()
        }
    }

    public func save(_ profile: PetProfile) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profile).write(to: fileURL, options: .atomic)
    }
}
