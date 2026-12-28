import Foundation

/// Everything the pet decides: what to do next, when to rest, when to ask for something, when to say hello.
/// It knows nothing about windows or drawing. The app tells it what it can sense and carries out what comes back,
/// and a test can live through a whole workday with it.
public final class PetMind {
    /// What the pet can tell about you and about where it is.
    public struct Senses {
        /// Seconds since you last touched the keyboard or mouse.
        public var idleSeconds: TimeInterval = 0
        public var fullScreen = false
        /// Your microphone has been open for a while.
        public var inCall = false
        /// It has only just been opened: you're dictating, most likely.
        public var talking = false
        /// Your music player is playing.
        public var musicOn = false
        public var mode: BodyMode = .grounded
        /// Put away behind a screen edge.
        public var hiding = false
        /// You're dragging it, or have the mouse down on it.
        public var inHand = false
        public var chasingYou = false
        public var ballInPlay = false
        /// A step it has to finish first (sitting down, getting up) is playing.
        public var midMove = false
        public var atHome = false
        public var secondsAwayFromHome: TimeInterval = 0
        public var canHop = false
        /// Coming over to ask, and not at the cursor yet.
        public var onItsWay = false
        /// You put it down here a little while ago.
        public var stayPut = false
        /// Nil on a Mac without one.
        public var battery: Battery?
        /// The other pet is over at your cursor, or saying something. This one waits for its turn.
        public var friendHasYou = false
        /// The other one keeps the focus timer.
        public var friendFocuses = false

        public init() {}

        /// Not a moment to draw attention to itself.
        public var hush: Bool { fullScreen || inCall }
    }

    public enum Event: Equatable {
        /// Start doing this (`brain.current` already says so).
        case begin(Behavior)
        /// You're back after a short pause and it was dozing.
        case wokeUp
        /// Show that it could do with this, without coming over.
        case hint(Need)
        /// Say a line from this mood.
        case say(mood: String)
        case moment(Moment)
        /// Say this right where it is, without coming over.
        case tell(Errand)
    }

    /// Why it comes over to you.
    public enum Errand: Equatable {
        case need(Need)
        case signIn(SignInReminder.Stage)
        case focusDone(minutes: Int)
        case battery(Drowsiness.Stage)

        /// The face it tells you with. Nil is its usual hopeful one.
        public var face: AnimState? {
            switch self {
            case .need: return nil
            case .signIn(let stage): return SignInReminder.face(for: stage)
            case .focusDone, .battery(.back): return .happy
            case .battery: return .yawn
            }
        }
    }

    public let needs: NeedsEngine
    public let brain: Brain
    public let boredom: BoredomTimer
    public let rest = RestMonitor()
    public private(set) var asking = Asking()
    /// The Ask for Care setting.
    public var asksForCare = true {
        didSet { if !asksForCare, askingFor != nil || brain.current == .beg { endErrand() } }
    }
    /// The Sign-in Reminder setting, and what it knows about when that ends.
    public var remindsOfSignIn = true {
        didSet {
            guard !remindsOfSignIn else { return }
            if case .signIn? = callingOut?.errand { callingOut = nil }
            if case .signIn? = errand { endErrand() }
        }
    }
    public var signIn = SignInReminder()
    /// What the battery does to it.
    public private(set) var drowsiness = Drowsiness()
    /// With two of them out, one tells you about what isn't its own: your sign-in, the timer, the battery, the new year.
    public var isLead = true
    /// The focus timer, from when you start it until it has told you that the time is up.
    public private(set) var focus: Focus?
    /// What it came over for, while `brain.current == .askCare`.
    public private(set) var errand: Errand?
    /// The face that goes with what it's telling you: scared when your sign-in has run out, happy when it's back.
    public var face: AnimState? { (errand ?? callingOut?.errand)?.face }
    /// What it came over to ask for.
    public var askingFor: Need? { if case .need(let n)? = errand { return n } else { return nil } }
    /// The screen is locked or asleep and nobody can see it: it rests, and a visit under way is off.
    public var isPaused = false {
        didSet {
            needs.isAway = isPaused
            if isPaused, errand != nil { endErrand() }
        }
    }

    /// It asks for nothing this long after you sit back down or it comes out from the screen edge.
    public var settleIn: TimeInterval = 10 * 60
    /// How long a visit waits for you once it's there, and how long the trip may take.
    public var visitSeconds: TimeInterval = 14
    public var longestTrip: TimeInterval = 30
    /// Friendly remarks while you work are this far apart.
    public var companyEvery: ClosedRange<TimeInterval> = 20 * 60...40 * 60

    private let clock: Clock
    private let calendar: Calendar
    private var askedAt = Date.distantPast
    private var hasArrived = false
    private var lastHere: Date
    private var lastRan = Date.distantPast
    private var nextCompany: Date
    private var welcome: (moment: Moment, until: Date)?
    private var restElapsed: TimeInterval = 0
    private var askElapsed: TimeInterval = 0
    private var quietSince: Date?
    /// Saying it without coming over: how many more times, and when next.
    private var callingOut: (errand: Errand, times: Int, next: Date)?
    private var nextReminder = Date.distantPast
    /// It has put its headphones on for the music you have on now.
    private var hasJoinedIn = false
    private var nextTune = Date.distantPast
    private var nextLookAtTheDate = Date.distantPast

    public init(needs: NeedsEngine, brain: Brain = Brain(), clock: Clock = SystemClock(), calendar: Calendar = .current) {
        self.needs = needs
        self.brain = brain
        self.clock = clock
        self.calendar = calendar
        boredom = BoredomTimer(clock: clock)
        lastHere = clock.now
        nextCompany = clock.now.addingTimeInterval(.random(in: companyEvery))
    }

    // MARK: What happens to it

    /// You petted it, played with it or looked after it.
    public func gotAttention() {
        callingOut = nil                   // heard
        boredom.noteInteraction()
        asking.gotAttention(at: clock.now)
    }

    /// You picked it up. That's contact, but it isn't an invitation to ask for more.
    public func pickedUp() { boredom.noteInteraction() }

    /// You put it away at a screen edge: "not now".
    public func putAway() { asking.ignored(at: clock.now) }

    public func ran() { lastRan = clock.now }

    /// Clicked while it's over at your cursor: returns what it wanted, which the caller now gives it. Nil when it only
    /// came to tell you something; then it's done.
    public func answer() -> Need? {
        guard brain.current == .askCare, errand != nil else { return nil }
        let need = askingFor
        errand = nil
        gotAttention()
        if need == nil { brain.finishCurrent() }
        return need
    }

    /// A trick it's doing, or trying to.
    public struct Attempt: Equatable {
        public let trick: Trick
        public let works: Bool
        /// That was the last bit of practice it needed.
        public let isMastered: Bool
        public var pose: AnimState { works ? trick.state : trick.muddle }
    }
    public private(set) var attempt: Attempt?

    public enum TrickAnswer: Equatable {
        case tries(Event)
        /// It has to grow into this one.
        case tooYoung(level: Int)
        case busy
    }

    /// You asked for a trick. It gets up from its book for it and goes back to that afterwards. Picked in the menu
    /// (`plainly`) you mean it, in a call as well.
    public func asked(for trick: Trick, _ s: Senses, plainly: Bool = false, luck: Double = .random(in: 0..<1)) -> TrickAnswer {
        var s = s
        if plainly { (s.inCall, s.fullScreen, s.talking) = (false, false, false) }
        guard isAtEase(s), s.mode == .grounded, brain.current != .trick else { return .busy }
        gotAttention()
        guard needs.level >= trick.level else { return .tooYoung(level: trick.level) }
        let works = needs.attempt(trick, luck: luck)
        attempt = Attempt(trick: trick, works: works, isMastered: works && needs.tries(of: trick) == Trick.mastered)
        return .tries(interrupt(.trick, for: 20))
    }

    /// Call whenever a behavior starts, however it came about. True when that ends a visit you ignored: nothing
    /// you did since it came over had to do with it.
    public func began(_ b: Behavior) -> Bool {
        if needs.state.isAsleep != b.countsAsSleep { needs.setAsleep(b.countsAsSleep) }
        if b != .trick { attempt = nil }
        guard b != .askCare, errand != nil else { return false }
        let asked = askingFor != nil
        errand = nil
        // Not clicking a reminder isn't ignoring the pet.
        guard asked, boredom.lastInteraction < askedAt else { return false }
        asking.ignored(at: clock.now)
        return true
    }

    public func wake() {
        if brain.current.countsAsSleep { brain.finishCurrent() }
        if needs.state.isAsleep { needs.setAsleep(false) }
    }

    /// Works alongside you for a while. With nothing else to hold on to it sits down with its book.
    public func startFocus(_ focus: Focus, settles: Bool) -> [Event] {
        self.focus = focus
        if errand != nil { endErrand() }
        guard settles else { return [] }
        wake()
        return [interrupt(.read, for: .random(in: brain.config.calmDurations[.read] ?? 180...480))]
    }

    public func stopFocus() { focus = nil }

    public var isFocusing: Bool { focus.map { !$0.isOver(at: clock.now) } ?? false }

    /// Comes over now.
    public func visit(_ errand: Errand) -> Event {
        self.errand = errand
        askedAt = clock.now
        hasArrived = false
        brain.interrupt(with: .askCare, duration: visitSeconds)
        return .begin(.askCare)
    }

    private func endErrand() {
        errand = nil
        brain.finishCurrent()
    }

    /// The app has just started, `after` seconds since it was last running. Always says something.
    public func launched(after: TimeInterval) {
        let now = clock.now
        let moment = Moments.comingBack(after: after, lastSeen: now.addingTimeInterval(-after), now: now, calendar: calendar)
        arrive(moment.flatMap { $0 == .glance ? nil : $0 } ?? .welcome(mood: "hello"), at: now)
    }

    private func arrive(_ moment: Moment, at now: Date) {
        welcome = (moment, now.addingTimeInterval(60))
        asking.hold(until: now.addingTimeInterval(settleIn))
        nextCompany = max(nextCompany, now.addingTimeInterval(settleIn))
    }

    // MARK: Every tick

    public func update(dt: TimeInterval, _ s: Senses) -> [Event] {
        let now = clock.now
        needs.isAway = s.hiding
        needs.tick()
        drowsiness.see(s.battery, at: now)
        noticeYou(s, now)
        updateVisit(s, now)
        var events = updateRest(dt: dt, s)
        if let hello = newYear(s, now) ?? greeting(s, now) { return events.filter { $0 != .wokeUp } + hello }
        // It gets up first; what to do next can wait until it has.
        if events.contains(.wokeUp) { return events }
        if let change = power(s, now) { return events + change }
        // While you're talking it's all ears; what to do next can wait for that as well.
        let listens = s.talking && Self.canListen.contains(brain.current)
        if !s.midMove, !listens, let next = brain.update(dt: dt, context(s)) { events.append(.begin(next)) }
        events += joinIn(s, now)
        let reminder = remind(s, now)
        events += reminder.isEmpty ? ask(dt: dt, s, now) : reminder
        events += remark(s, now)
        return Self.lastBegin(events)
    }

    /// Something picked and then replaced in the same moment never happened. Starting it would look like the visit
    /// that replaced it had been ignored.
    private static func lastBegin(_ events: [Event]) -> [Event] {
        func begins(_ e: Event) -> Bool { if case .begin = e { return true } else { return false } }
        guard let last = events.lastIndex(where: begins) else { return events }
        return events.indices.filter { $0 == last || !begins(events[$0]) }.map { events[$0] }
    }

    /// Noticing that you were gone needs no lock or sleep notice: it's simply been long since you touched anything.
    private func noticeYou(_ s: Senses, _ now: Date) {
        // Out from the screen edge, or after a call: it leaves you alone a while longer, up to as long as that took.
        if s.hiding || s.hush {
            quietSince = quietSince ?? now
        } else if let since = quietSince {
            asking.hold(until: now.addingTimeInterval(min(settleIn, max(0, now.timeIntervalSince(since)))))
            quietSince = nil
        }
        // Two of them asking one after the other would be a lot.
        if s.friendHasYou { asking.hold(until: now.addingTimeInterval(4 * 60)) }
        // Talking in a call or watching something full screen, you're here without touching anything.
        guard s.idleSeconds < 5 || s.hush else { return }
        if let moment = Moments.comingBack(after: now.timeIntervalSince(lastHere), lastSeen: lastHere, now: now, calendar: calendar) {
            arrive(moment, at: now)
        }
        lastHere = now
    }

    /// The clock on a visit starts when it gets there. A call or a full screen app starting calls it off, which isn't
    /// the same as being ignored.
    private func updateVisit(_ s: Senses, _ now: Date) {
        guard brain.current == .askCare, let errand else { return }
        // You signed in while it stood there telling you to: it cheers up on the spot.
        if case .signIn(let stage) = errand, stage != .back, signIn.due(at: now) == .back {
            self.errand = .signIn(.back)
            brain.extend(to: visitSeconds)
            return
        }
        // Or plugged it in.
        if errand == .battery(.last), s.battery?.isPluggedIn == true {
            self.errand = .battery(.back)
            told(.battery(.last), now)
            brain.extend(to: visitSeconds)
            return
        }
        if s.hush {
            endErrand()
        } else if !s.onItsWay {
            hasArrived = true
            told(errand, now)
            // It doesn't walk off in the middle of your sentence.
            if s.talking { brain.extend(to: 4) }
        } else if !hasArrived, now.timeIntervalSince(askedAt) < longestTrip {
            brain.extend(to: visitSeconds)
        }
    }

    private func context(_ s: Senses) -> BrainContext {
        var ctx = BrainContext(needs: needs.state, lowThreshold: needs.config.lowThreshold, canHop: s.canHop, atHome: s.atHome,
                               secondsAwayFromHome: s.secondsAwayFromHome, bored: boredom.isBored(needs.state),
                               secondsSinceInteraction: boredom.secondsSinceInteraction, stayPut: s.stayPut,
                               hush: s.hush || s.talking || isFocusing || s.friendFocuses)
        ctx.musicOn = s.musicOn
        ctx.working = isFocusing || s.friendFocuses
        ctx.sleepy = drowsiness.isSleepy
        return ctx
    }

    /// Dozes off when you step away or something is full screen. Looks twice a second, not every frame.
    private func updateRest(dt: TimeInterval, _ s: Senses) -> [Event] {
        restElapsed += dt
        guard restElapsed >= 0.5 else { return [] }
        defer { restElapsed = 0 }
        // A nap or a doze over the book is already rest; it mustn't yawn over it.
        let busy = s.inHand || s.chasingYou || s.hiding || [.held, .roaming, .clinging, .peeking].contains(s.mode)
            || [.ballChase, .sleep, .readSleep].contains(brain.current)
        switch rest.update(dt: restElapsed, idleSeconds: s.idleSeconds, fullScreen: s.fullScreen, busy: busy) {
        case .startYawn?: return [interrupt(.yawn, for: .infinity)]
        case .fallAsleep?: return [interrupt(.idleSleep, for: .infinity)]
        case .wake?:
            guard brain.current == .yawn || brain.current == .idleSleep else { return [] }
            brain.finishCurrent()
            needs.setAsleep(false)
            return [.wokeUp]
        case nil:
            // Still resting but something (a fall) took it out of its sleep: settle back down.
            guard rest.phase == .asleep, brain.current != .idleSleep, brain.current != .fall, s.mode == .grounded, !busy else { return [] }
            return [interrupt(.idleSleep, for: .infinity)]
        }
    }

    private func interrupt(_ b: Behavior, for seconds: TimeInterval) -> Event {
        brain.interrupt(with: b, duration: seconds)
        return .begin(b)
    }

    private static let busyDoing: Set<Behavior> = [.eat, .drink, .bath, .fetch, .ballChase, .greet, .yawn, .dangle, .fall,
                                                   .chaseMe, .askCare, .beg, .peek, .arrive, .hopToWindow, .trick, .together]

    /// Poses it can look up from to listen to you.
    private static let canListen: Set<Behavior> = [.idle, .sit, .read, .music, .watchTV]

    /// You aren't in the middle of something, and it's where you can see it.
    private func isGoodTime(_ s: Senses) -> Bool {
        !s.hush && !s.talking && !s.hiding && !s.inHand && !s.chasingYou && !s.ballInPlay
            && (s.mode == .grounded || s.mode == .clinging)
    }

    /// Nor is the pet.
    private func isAtEase(_ s: Senses) -> Bool {
        isGoodTime(s) && !brain.current.countsAsSleep && !Self.busyDoing.contains(brain.current)
    }

    /// Free to say or ask for something of its own accord.
    private func isFree(_ s: Senses) -> Bool { isAtEase(s) && !isFocusing && !s.friendFocuses && !s.friendHasYou }

    /// How it is about doing something with the other pet: nothing keeps it from something quiet, or from anything.
    public func isUpForIt(_ s: Senses) -> (quiet: Bool, lively: Bool) {
        let quiet = isAtEase(s) && !s.midMove && s.mode == .grounded && welcome == nil && callingOut == nil
        return (quiet, quiet && isFree(s) && !drowsiness.isSleepy && needs.state.energy > brain.config.bedtimeEnergy)
    }

    /// You put music on: on go its headphones. It nods along for a few minutes, and more often than otherwise for as
    /// long as there's music. When that stops while it's listening, it takes them off.
    private func joinIn(_ s: Senses, _ now: Date) -> [Event] {
        guard s.musicOn != hasJoinedIn, !s.midMove else { return [] }
        guard s.musicOn else {
            hasJoinedIn = false
            return brain.current == .music && isAtEase(s) ? [interrupt(.sit, for: 8)] : []
        }
        guard brain.current != .music else {
            hasJoinedIn = true
            return []
        }
        guard isAtEase(s), s.mode == .grounded, s.idleSeconds < 60, needs.state.energy >= brain.config.bedtimeEnergy else { return [] }
        hasJoinedIn = true
        let begin = interrupt(.music, for: .random(in: brain.config.calmDurations[.music] ?? 180...420))
        guard !isFocusing, now >= nextTune else { return [begin] }
        nextTune = now.addingTimeInterval(2 * 3600)
        return [begin, .say(mood: "music")]
    }

    /// The first moment of the year you're there for, midnight if you're up: a wave, a wish and some fireworks.
    private func newYear(_ s: Senses, _ now: Date) -> [Event]? {
        guard isLead, now >= nextLookAtTheDate else { return nil }
        nextLookAtTheDate = now.addingTimeInterval(1)
        guard s.idleSeconds < 30, isGoodTime(s), !isFocusing, let year = needs.yearToCelebrate(calendar: calendar) else { return nil }
        if s.mode == .grounded, brain.current.countsAsSleep, rest.phase == .awake { wake() }
        guard isFree(s), !s.midMove else { return nil }
        needs.celebrated(year: year)
        welcome = nil
        return (s.mode == .grounded ? [interrupt(.greet, for: 7)] : []) + [.moment(.newYear(year))]
    }

    /// Says hello once it can: a wave from the floor, just the words while it's holding on to a window.
    private func greeting(_ s: Senses, _ now: Date) -> [Event]? {
        guard let hello = welcome else { return nil }
        guard now < hello.until, !s.hiding else {
            welcome = nil
            return nil
        }
        guard s.idleSeconds < 5 else { return nil }
        // Napping when you walk in: that's worth waking up for.
        if s.mode == .grounded, !s.hush, brain.current.countsAsSleep, rest.phase == .awake, hello.moment != .glance { wake() }
        guard isFree(s), !s.midMove else { return nil }
        welcome = nil
        var events: [Event] = []
        if s.mode == .grounded, hello.moment != .glance { events.append(interrupt(.greet, for: 4.5)) }
        events.append(.moment(hello.moment))
        if hello.moment != .glance, let days = needs.daysToCelebrate(calendar: calendar) { events.append(.moment(.daysTogether(days))) }
        return events
    }

    private func ask(dt: TimeInterval, _ s: Senses, _ now: Date) -> [Event] {
        askElapsed += dt
        guard askElapsed >= 1 else { return [] }
        askElapsed = 0
        guard asksForCare, welcome == nil,
              let ask = asking.next(needs: needs.state, now: now, secondsSinceInteraction: boredom.secondsSinceInteraction,
                                    blocked: !isFree(s) || s.midMove || s.idleSeconds > 60,
                                    canVisit: s.mode == .grounded,
                                    afterExercise: now.timeIntervalSince(lastRan) < 120) else { return [] }
        switch ask {
        case .visit(let need):
            asking.asked(ask, at: now)
            return [visit(.need(need))]
        case .hint(let need):
            asking.asked(ask, at: now)
            return (s.mode == .grounded ? [interrupt(.beg, for: 5)] : []) + [.hint(need)]
        }
    }

    /// What it has to tell you, if anything. `loud`: also in a full screen app, or when you've put it away.
    private func news(_ s: Senses, _ now: Date) -> (errand: Errand, loud: Bool)? {
        guard isLead else { return nil }
        if let focus, focus.isOver(at: now) {
            // You asked for it, so it says so in full screen as well. A call it doesn't talk through.
            if focus.isOldNews(at: now) { self.focus = nil }
            else if !s.inCall, s.idleSeconds < 60 || s.fullScreen { return (.focusDone(minutes: focus.minutes), true) }
        }
        if drowsiness.due(at: now) == .last, s.idleSeconds < 60 || s.hush { return (.battery(.last), true) }
        guard remindsOfSignIn, s.idleSeconds < 60 || s.hush, let stage = signIn.due(at: now) else { return nil }
        return (.signIn(stage), stage == .last)
    }

    /// It has told you, or it's there and about to.
    private func told(_ errand: Errand, _ now: Date) {
        switch errand {
        case .need: break
        case .signIn(let stage): signIn.tell(stage, at: now)
        case .focusDone:
            focus = nil
            // Your break is a good time to look after it, but this first.
            asking.hold(until: now.addingTimeInterval(90))
        case .battery(let stage): drowsiness.tell(stage, at: now)
        }
    }

    /// The battery gets low and it yawns and says so, right where it is. You plug it in and it's wide awake again.
    private func power(_ s: Senses, _ now: Date) -> [Event]? {
        guard isLead, welcome == nil, !s.midMove, s.idleSeconds < 60, let stage = drowsiness.due(at: now), stage != .last,
              isGoodTime(s) else { return nil }
        if stage == .back, brain.current.countsAsSleep, rest.phase == .awake { wake() }
        // Napping already, it mumbles it in its sleep.
        guard isAtEase(s) || brain.current.countsAsSleep else { return nil }
        told(.battery(stage), now)
        let yawns = stage == .low && s.mode == .grounded && !brain.current.countsAsSleep
        return (yawns ? [interrupt(.yawn, for: 4)] : []) + [.tell(.battery(stage))]
    }

    /// Your sign-in is ending or the focus timer is up: it comes over and says so, waking up for it if it has to. In a
    /// call or a full screen app it holds the first sign-in reminder back, and says the last one from where it is.
    private func remind(_ s: Senses, _ now: Date) -> [Event] {
        if let c = callingOut, now >= c.next {
            callingOut = c.times > 1 ? (c.errand, c.times - 1, now.addingTimeInterval(Self.callEvery)) : nil
            return [.tell(c.errand)]
        }
        guard welcome == nil, now >= nextReminder, !s.inHand, !s.talking, let (errand, loud) = news(s, now) else { return [] }
        if s.hush || s.chasingYou || s.mode == .clinging {
            // Words only. Behind the screen edge there's nowhere to put them.
            guard !s.hiding, !s.hush || loud else { return [] }
            told(errand, now)
            callingOut = (errand, 2, now.addingTimeInterval(Self.callEvery))
            return [.tell(errand)]
        }
        // You put it away, so it only comes out for what can't wait.
        guard s.hiding ? loud : s.mode == .grounded, !s.ballInPlay, !s.midMove else { return [] }
        if brain.current.countsAsSleep { wake() }
        guard s.hiding || !Self.busyDoing.contains(brain.current) else { return [] }
        nextReminder = now.addingTimeInterval(60)          // if it never gets there, it tries again
        return [visit(errand)]
    }

    private static let callEvery: TimeInterval = 3.2

    /// A new level as soon as it's reached, and now and then, while you're working and it's content, something friendly.
    private func remark(_ s: Senses, _ now: Date) -> [Event] {
        guard isFree(s), !s.midMove, s.idleSeconds < 60, welcome == nil else { return [] }
        if let level = needs.levelToCelebrate() { return [.moment(.level(level))] }
        guard now >= nextCompany, Need.allCases.allSatisfy({ !needs.isLow($0) }) else { return [] }
        nextCompany = now.addingTimeInterval(.random(in: companyEvery))
        return [.say(mood: Moments.isLate(now, calendar: calendar) ? "late" : "company")]
    }
}
