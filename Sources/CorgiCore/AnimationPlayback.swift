import Foundation

/// A piece of a pet's art: a pose's own loop, or a named bridge between poses.
public enum Art: Hashable {
    case state(AnimState)
    case bridge(String)
}

/// Animation operations used by the presentation policy, independent of the rendering framework.
public protocol AnimationPlaybackBackend: AnyObject {
    func play(_ state: AnimState)
    /// Plays one resolved cycle, even if its manifest loops, and reports the actual duration.
    /// Returns nil when unsupported. Replacing playback cancels its completion.
    @discardableResult
    func playOnce(_ state: AnimState, completion: @escaping () -> Void) -> TimeInterval?
    /// Seconds until the current loop can be left without a jump (see `LoopBreak`). Nil when unknown.
    func timeToCycleBoundary(parts: Int) -> TimeInterval?
    /// Plays a named bridge animation once (see `Bridge`). Returns nil when the pack doesn't have it.
    @discardableResult
    func playBridge(_ name: String, completion: @escaping () -> Void) -> TimeInterval?
    /// Starts loading `art` in the background, in this order, and says whether all of it can play right away.
    @discardableResult
    func prepare(_ art: [Art]) -> Bool
}

extension AnimationPlaybackBackend {
    @discardableResult
    public func prepare(_ art: [Art]) -> Bool { true }
    public func playOnce(_ state: AnimState, completion: @escaping () -> Void) -> TimeInterval? { nil }
    public func timeToCycleBoundary(parts: Int) -> TimeInterval? { nil }
    public func playBridge(_ name: String, completion: @escaping () -> Void) -> TimeInterval? { nil }
}

/// Owns temporary poses without letting old completions replace a newer physical or behavior state.
public final class AnimationPlayback {
    private struct Reaction {
        let id: UInt64
        let state: AnimState
        let mode: BodyMode
        var remaining: TimeInterval
    }

    private struct Transition {
        let target: AnimState
        /// What it's changing pose for.
        var purpose: Behavior?
        var steps: [TransitionStep]
        /// Changes with every step, so a late completion from an earlier step is ignored.
        var token: UInt64
        var remaining: TimeInterval
        var current: TransitionStep?
        /// The next step's art isn't loaded yet: what's on screen keeps playing until it is.
        var isWaiting = false
        var waited: TimeInterval = 0
    }

    /// Past this it plays anyway and takes the hitch.
    static let longestWait: TimeInterval = 1
    /// A loop with no good place to stop for longer than this is left where it is: the pet answers you
    /// rather than sitting through the rest of a ten-second scene on TV first.
    static let longestFinish: TimeInterval = 2.5

    private let backend: any AnimationPlaybackBackend
    private var reaction: Reaction?
    private var transition: Transition?
    private var nextID: UInt64 = 0
    public private(set) var currentState: AnimState?
    public var reactionState: AnimState? { reaction?.state }
    /// The loop it's on its way to while in-between poses play.
    public var transitionTarget: AnimState? { transition?.target }
    public var graph: TransitionGraph
    /// Called with each routing decision, for debugging.
    public var trace: ((String) -> Void)?

    /// Standing, roaming toward the cursor or hiding behind a screen edge, poses go through bridges;
    /// in the air, held or clinging they switch directly.
    static func routes(_ mode: BodyMode) -> Bool { mode == .grounded || mode == .roaming || mode == .peeking }

    public init(backend: any AnimationPlaybackBackend, graph: TransitionGraph = .init()) {
        self.backend = backend
        self.graph = graph
    }

    /// The art of these reactions as it would do them now.
    public func art(for reactions: [AnimState]) -> [Art] {
        reactions.compactMap { graph.reaction($0, from: currentState) }.map(Art.state)
    }

    @discardableResult
    public func requestReaction(_ state: AnimState, mode: BodyMode) -> Bool {
        reconcile(mode: mode)
        switch (state, mode) {
        case (.land, .grounded), (.happy, .grounded), (.wiggle, .grounded), (.letGo, .airborne): break
        default: return false
        }
        guard let state = graph.reaction(state, from: currentState) else { return false }
        if reaction?.state == state { return true }
        // Hiding behind a screen edge it doesn't pop out for a wiggle; the caller still shows hearts.
        if mode != .airborne, let shown = transition?.target ?? currentState, TransitionGraph.edgeEntries[shown] != nil {
            return false
        }
        // Hover/click feedback must not cut a landing short.
        if reaction?.state == .land { return false }
        transition = nil

        nextID &+= 1
        let id = nextID
        // Install ownership before calling a backend: completion may be synchronous.
        reaction = Reaction(id: id, state: state, mode: mode, remaining: .infinity)
        currentState = state
        let duration = backend.playOnce(state) { [weak self] in self?.finish(id: id) }
        guard reaction?.id == id else { return true }
        guard let duration, duration.isFinite, duration > 0 else {
            finish(id: id)
            return false
        }
        // Completion is authoritative. This grace period only recovers a missing callback.
        // It advances with controller time, so screen pause does not consume it.
        let timeout = duration + max(1, duration * 0.25)
        guard timeout.isFinite else {
            finish(id: id)
            return false
        }
        reaction?.remaining = timeout
        return true
    }

    public func advance(dt: TimeInterval, mode: BodyMode) {
        reconcile(mode: mode)
        guard dt.isFinite, dt > 0 else { return }
        if var active = reaction {
            active.remaining -= dt
            reaction = active
            if active.remaining <= 0 { finish(id: active.id) }
            return
        }
        if var t = transition {
            t.remaining -= dt
            if t.isWaiting { t.waited += dt }
            transition = t
            if t.remaining <= 0 { nextStep(token: t.token) }
        }
    }

    public func cancelReaction() {
        guard let r = reaction else { return }
        reaction = nil
        currentState = settledPose(after: r.state)
    }

    /// The pose a reaction leaves it in, so the next change still routes through bridges:
    /// a landing or a wiggle ends standing, a happy hop ends sitting. In the air there's no pose to route from.
    private func settledPose(after state: AnimState) -> AnimState? {
        if state == .letGo { return nil }
        return graph.hub(state) ?? .idle
    }

    /// Pause only the grounded behavior clock and its locomotion command, never gravity.
    /// Also true while a one-shot step (sitting down, getting up, a yawn) plays, so it doesn't slide. Breaking into a
    /// run isn't one of those: it runs on.
    public func holdsGroundedMotion(in mode: BodyMode) -> Bool {
        if mode == .grounded && reaction?.mode == .grounded { return true }
        guard let step = oneShot(in: mode) else { return false }
        if case .bridge(let name, _) = step { return !Bridge.travels(name) }
        return true
    }

    /// The step on screen that plays once, from start to end.
    private func oneShot(in mode: BodyMode) -> TransitionStep? {
        guard mode == .grounded || mode == .roaming else { return nil }
        let step = transition.flatMap { $0.isWaiting ? $0.steps.first ?? $0.current : $0.current }
        switch step {
        case .once?, .bridge?: return step
        default: return nil
        }
    }

    /// Show `state` as the looping animation, going through in-between poses when the posture changes.
    /// `purpose` is what it's doing it for. A bridge holds the pet still, which would otherwise read as "stopped" and
    /// turn it back (run -> sit -> run ...), so it keeps heading where it was going until the purpose changes.
    public func update(_ state: AnimState, mode: BodyMode, for purpose: Behavior? = nil) {
        reconcile(mode: mode)
        guard reaction == nil else { return }
        if let t = transition {
            if t.target == state {
                transition?.purpose = purpose
                return
            }
            if let purpose, t.purpose == purpose, oneShot(in: mode) != nil { return }
            // Changed its mind halfway: plan again from the pose on screen.
            transition = nil
        } else if state == currentState {
            return
        }
        let steps = Self.routes(mode) ? currentState.map { graph.plan(from: $0, to: state) } ?? [] : []
        trace?("\(currentState?.rawValue ?? "nil") -> \(state.rawValue) mode=\(mode) steps=\(steps)")
        // Load everything on the way there now, so each step is ready by its turn.
        let ready = !Self.routes(mode) || backend.prepare(steps.compactMap(\.art) + [.state(state)])
        guard !steps.isEmpty || !ready else {
            currentState = state
            backend.play(state)
            return
        }
        transition = Transition(target: state, purpose: purpose, steps: steps, token: 0, remaining: 0)
        nextStep(token: 0)
    }

    private func nextStep(token: UInt64) {
        guard var t = transition, t.token == token else { return }
        if t.waited < Self.longestWait, let art = t.steps.first.map(\.art) ?? .state(t.target), !backend.prepare([art]) {
            t.isWaiting = true
            t.remaining = 0
            transition = t
            return
        }
        t.isWaiting = false
        t.waited = 0
        nextID &+= 1
        t.token = nextID
        guard !t.steps.isEmpty else {
            transition = nil
            currentState = t.target
            backend.play(t.target)
            return
        }
        let step = t.steps.removeFirst()
        t.current = step
        let mine = t.token
        switch step {
        case .finish(let s):
            // The loop already on screen keeps going until its next natural break.
            let wait = currentState == s ? backend.timeToCycleBoundary(parts: graph.finishParts[s.base] ?? 1) ?? 0 : 0
            t.remaining = wait <= Self.longestFinish ? wait : 0
            transition = t
            if t.remaining <= 0 { nextStep(token: mine) }
        case .hold(let s, let seconds):
            t.remaining = seconds
            transition = t
            currentState = s
            backend.play(s)
        case .once, .bridge:
            t.remaining = .infinity
            transition = t
            currentState = step.state
            let done: () -> Void = { [weak self] in self?.nextStep(token: mine) }
            let duration: TimeInterval?
            if case .bridge(let name, _) = step { duration = backend.playBridge(name, completion: done) }
            else { duration = backend.playOnce(step.state, completion: done) }
            guard transition?.token == mine else { return }   // finished synchronously
            guard let duration, duration.isFinite, duration > 0 else {
                nextStep(token: mine)
                return
            }
            // Completion is authoritative; this only recovers a lost callback.
            transition?.remaining = duration + max(1, duration * 0.25)
        }
    }

    private func reconcile(mode: BodyMode) {
        if let reaction, reaction.mode != mode { cancelReaction() }
        if transition != nil && !Self.routes(mode) { transition = nil }
    }

    private func finish(id: UInt64) {
        guard reaction?.id == id else { return }
        cancelReaction()
    }
}
