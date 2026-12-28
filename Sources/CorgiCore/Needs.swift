import Foundation

public enum Need: String, Codable, CaseIterable {
    case hunger, happiness, energy, cleanliness, thirst

    /// Shown when the pack or the doodles have nothing better.
    public var emoji: String {
        switch self {
        case .hunger: return "🍖"
        case .cleanliness: return "🛁"
        case .thirst: return "💧"
        case .energy: return "💤"
        case .happiness: return "🎾"
        }
    }
}

public struct NeedsConfig: Codable, Equatable {
    public var hungerPerHour = -8.0
    public var happinessPerHour = -5.0
    public var energyAwakePerHour = -6.0
    public var energyAsleepPerHour = 20.0
    public var cleanlinessPerHour = -3.0
    public var thirstPerHour = -10.0
    public var lowThreshold = 30.0
    /// While it rests (asleep, put away, the screen locked or the app closed) needs drop at this share of their
    /// usual speed, and never below `restingFloor`, so a night away doesn't bring you back to a miserable pet.
    public var restingShare = 0.25
    public var restingFloor = 40.0
    public var feedAmount = 60.0
    public var petAmount = 5.0
    public var petsPerMinute = 10
    public var playAmount = 40.0
    public var bathAmount = 70.0
    public var drinkAmount = 70.0
    public var catchAmount = 10.0
    /// Extra cost per minute of running hard (zoomies, Chase Me, ball chases) and of walking about.
    public var hardThirstPerMinute = 5.0
    public var hardHungerPerMinute = 1.5
    public var hardEnergyPerMinute = 2.0
    public var lightThirstPerMinute = 0.3
    public var lightHungerPerMinute = 0.1

    public init() {}
    public static let `default` = NeedsConfig()
}

public struct NeedsState: Codable, Equatable {
    public var hunger: Double
    public var happiness: Double
    public var energy: Double
    public var cleanliness: Double
    public var thirst: Double
    public var isAsleep: Bool
    public var careXP: Int
    public var lastSaved: Date
    public var firstMet: Date
    /// The last level and the last round number of days together it has celebrated. Nil in saves from before.
    public var celebratedLevel: Int?
    public var celebratedDays: Int?
    /// The last New Year it wished you.
    public var celebratedYear: Int?
    /// How often it has tried each trick, by its name.
    public var tricks: [String: Int] = [:]

    public static func fresh(at date: Date) -> NeedsState {
        NeedsState(hunger: 70, happiness: 70, energy: 70, cleanliness: 70, thirst: 70,
                   isAsleep: false, careXP: 0, lastSaved: date, firstMet: date)
    }

    public init(hunger: Double, happiness: Double, energy: Double, cleanliness: Double, thirst: Double = 70,
                isAsleep: Bool, careXP: Int, lastSaved: Date, firstMet: Date) {
        self.hunger = hunger
        self.happiness = happiness
        self.energy = energy
        self.cleanliness = cleanliness
        self.thirst = thirst
        self.isAsleep = isAsleep
        self.careXP = careXP
        self.lastSaved = lastSaved
        self.firstMet = firstMet
    }

    private enum CodingKeys: String, CodingKey {
        case hunger, happiness, energy, cleanliness, thirst, isAsleep, careXP, lastSaved, firstMet, celebratedLevel, celebratedDays, celebratedYear, tricks
    }

    /// Saves from before thirst existed load with thirst at 70.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hunger = try c.decode(Double.self, forKey: .hunger)
        happiness = try c.decode(Double.self, forKey: .happiness)
        energy = try c.decode(Double.self, forKey: .energy)
        cleanliness = try c.decode(Double.self, forKey: .cleanliness)
        thirst = try c.decodeIfPresent(Double.self, forKey: .thirst) ?? 70
        isAsleep = try c.decode(Bool.self, forKey: .isAsleep)
        careXP = try c.decode(Int.self, forKey: .careXP)
        lastSaved = try c.decode(Date.self, forKey: .lastSaved)
        firstMet = try c.decode(Date.self, forKey: .firstMet)
        celebratedLevel = try c.decodeIfPresent(Int.self, forKey: .celebratedLevel)
        celebratedDays = try c.decodeIfPresent(Int.self, forKey: .celebratedDays)
        celebratedYear = try c.decodeIfPresent(Int.self, forKey: .celebratedYear)
        tricks = try c.decodeIfPresent([String: Int].self, forKey: .tricks) ?? [:]
    }

    public subscript(need: Need) -> Double {
        get {
            switch need {
            case .hunger: return hunger
            case .happiness: return happiness
            case .energy: return energy
            case .cleanliness: return cleanliness
            case .thirst: return thirst
            }
        }
        set {
            switch need {
            case .hunger: hunger = newValue
            case .happiness: happiness = newValue
            case .energy: energy = newValue
            case .cleanliness: cleanliness = newValue
            case .thirst: thirst = newValue
            }
        }
    }
}

public final class NeedsEngine {
    public private(set) var state: NeedsState
    public let config: NeedsConfig
    let clock: Clock
    private var lastTick: Date

    public init(state: NeedsState, config: NeedsConfig = .default, clock: Clock) {
        self.state = state
        self.config = config
        self.clock = clock
        self.lastTick = clock.now
    }

    /// Put away, or you're not here: it rests, whatever pose it's in.
    public var isAway = false {
        willSet { if newValue != isAway { tick() } }
    }

    private func change(_ need: Need, hours: Double, resting: Bool) -> Double {
        let old = state[need]
        let rate: Double
        switch need {
        case .hunger: rate = config.hungerPerHour
        case .happiness: rate = config.happinessPerHour
        case .cleanliness: rate = config.cleanlinessPerHour
        case .thirst: rate = config.thirstPerHour
        case .energy: rate = resting ? config.energyAsleepPerHour : config.energyAwakePerHour
        }
        guard resting, rate < 0 else { return min(100, max(0, old + rate * hours)) }
        return max(min(old, config.restingFloor), old + rate * config.restingShare * hours)
    }

    /// The time since `state.lastSaved`, when the app was closed, spent resting. Returns how long that was.
    @discardableResult
    public func catchUpOffline() -> TimeInterval {
        let elapsed = max(0, clock.now.timeIntervalSince(state.lastSaved))
        for need in Need.allCases { state[need] = change(need, hours: elapsed / 3600, resting: true) }
        lastTick = clock.now
        return elapsed
    }

    public func tick() {
        let now = clock.now
        let hours = max(0, now.timeIntervalSince(lastTick)) / 3600
        lastTick = max(lastTick, now)
        for need in Need.allCases { state[need] = change(need, hours: hours, resting: state.isAsleep || isAway) }
    }

    public func isLow(_ need: Need) -> Bool {
        state[need] < config.lowThreshold
    }

    private var petTimes: [Date] = []

    public var level: Int {
        1 + Int((Double(state.careXP) / 10).squareRoot())
    }

    private func restore(_ need: Need, by amount: Double) {
        tick()
        state[need] = min(100, state[need] + amount)
        state.careXP += 1
    }

    public func feed() { restore(.hunger, by: config.feedAmount) }
    public func play() { restore(.happiness, by: config.playAmount) }
    public func bath() { restore(.cleanliness, by: config.bathAmount) }
    public func drink() { restore(.thirst, by: config.drinkAmount) }

    /// Running around makes it thirsty first, then hungry and tired.
    public func exert(_ e: Exertion, seconds: TimeInterval) {
        let minutes = max(0, seconds) / 60
        func drain(_ need: Need, _ perMinute: Double) { state[need] = max(0, state[need] - perMinute * minutes) }
        switch e {
        case .rest: return
        case .light:
            drain(.thirst, config.lightThirstPerMinute)
            drain(.hunger, config.lightHungerPerMinute)
        case .hard:
            drain(.thirst, config.hardThirstPerMinute)
            drain(.hunger, config.hardHungerPerMinute)
            drain(.energy, config.hardEnergyPerMinute)
        }
    }

    /// Returns false when the per-minute pet limit is reached.
    @discardableResult
    public func pet() -> Bool { rateLimitedHappiness(config.petAmount) }

    /// Catching the corgi in Chase Me. Shares the pet rate limit.
    @discardableResult
    public func catchPet() -> Bool { rateLimitedHappiness(config.catchAmount) }

    /// It had fun with the other pet. No experience for that: you weren't part of it.
    public func hadFun() { state.happiness = min(100, state.happiness + config.petAmount) }

    private func rateLimitedHappiness(_ amount: Double) -> Bool {
        let now = clock.now
        petTimes.removeAll { now.timeIntervalSince($0) >= 60 || $0 > now }
        guard petTimes.count < config.petsPerMinute else { return false }
        petTimes.append(now)
        restore(.happiness, by: amount)
        return true
    }

    // MARK: Tricks

    public func tries(of trick: Trick) -> Int { state.tricks[trick.rawValue] ?? 0 }
    private var wrongInARow = 0

    /// Has a go at it, `luck` from 0 to 1. The more it practises the more often it goes right, and it's as pleased with
    /// one that does as with a pet.
    func attempt(_ trick: Trick, luck: Double) -> Bool {
        let tries = tries(of: trick)
        state.tricks[trick.rawValue] = tries + 1
        let works = luck < Trick.chance(tries: tries) || wrongInARow >= Trick.mostWrong
        wrongInARow = works ? 0 : wrongInARow + 1
        if works { pet() }
        return works
    }

    public func setAsleep(_ asleep: Bool) {
        tick()
        state.isAsleep = asleep
    }

    /// The new level or number of days to celebrate, once each. A save from before this existed starts from where it is.
    func levelToCelebrate() -> Int? {
        defer { state.celebratedLevel = level }
        guard let last = state.celebratedLevel, level > last else { return nil }
        return level
    }

    func daysToCelebrate(calendar: Calendar) -> Int? {
        let reached = Moments.milestone(days: Moments.days(from: state.firstMet, to: clock.now, calendar: calendar))
        defer { state.celebratedDays = reached }
        guard let last = state.celebratedDays, reached > last else { return nil }
        return reached
    }

    /// The year that begins today, until it has been celebrated.
    func yearToCelebrate(calendar: Calendar) -> Int? {
        let today = calendar.dateComponents([.year, .month, .day], from: clock.now)
        guard today.month == 1, today.day == 1, let year = today.year, year != state.celebratedYear else { return nil }
        return year
    }

    func celebrated(year: Int) { state.celebratedYear = year }

    public func markSaved() {
        tick()
        state.lastSaved = clock.now
    }
}
