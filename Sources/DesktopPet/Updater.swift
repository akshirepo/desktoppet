#if canImport(AppKit)
import AppKit
import CorgiCore

/// Looks on GitHub for commits newer than this build (`bundle.sh` records its commit in Info.plist as DPCommit) and
/// installs them: `update.sh` downloads the source to a folder of its own, builds it and swaps the app.
final class Updater {
    enum State: Equatable {
        case upToDate
        case available(AvailableUpdate)
        case updating(AvailableUpdate, UpdateProgress)
        case failed(AvailableUpdate, UpdateProblem)
        /// The new version is in place and this one is still running.
        case installed(AvailableUpdate)
    }

    private(set) var state: State = .upToDate {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    /// Called once for each new latest commit it finds.
    var onFound: ((AvailableUpdate) -> Void)?

    let builtCommit = (Bundle.main.object(forInfoDictionaryKey: "DPCommit") as? String).flatMap { $0.isEmpty ? nil : $0 }
    private let script = Resources.url("update.sh")
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/DesktopPet/update.log")
    static let changesURL = URL(string: "https://github.com/\(UpdateCheck.repo)/commits/\(UpdateCheck.branch)")!
    private var timer: Timer?
    private var announced: String?
    private var run: UpdateRun?

    var update: AvailableUpdate? {
        switch state {
        case .upToDate: return nil
        case .available(let u), .updating(let u, _), .failed(let u, _), .installed(let u): return u
        }
    }

    /// It's an app somewhere it may be replaced. Otherwise it can only point at GitHub.
    var canInstall: Bool {
        let app = Bundle.main.bundleURL
        return script != nil && app.pathExtension == "app"
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Where updates are downloaded and built. macOS may empty it; then the next update downloads everything again.
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DesktopPet/Source", isDirectory: true)

    func start() {
        guard builtCommit != nil else {
            NSLog("DesktopPet: built without a commit id, so it can't check for updates")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check() }
    }

    /// What a check found. `unknown` carries a sentence to show: why it couldn't tell.
    enum CheckResult: Equatable {
        case upToDate
        case available(AvailableUpdate)
        case unknown(String)
    }

    /// Asks GitHub whether there's anything newer than this build. The timed checks ignore `done`; a check the
    /// user asked for uses it to say what happened, including when it couldn't find out.
    func check(then done: ((CheckResult) -> Void)? = nil) {
        func finish(_ result: CheckResult) {
            DispatchQueue.main.async { [weak self] in
                switch result {
                case .upToDate: self?.found(nil)
                case .available(let update): self?.found(update)
                case .unknown: break                      // keep whatever was known and try again next time
                }
                done?(result)
            }
        }
        guard let commit = builtCommit, let url = UpdateCheck.compareURL(from: commit) else {
            return finish(.unknown("This copy doesn't know which version it was built from. Rebuild it with scripts/bundle.sh."))
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200?:
                guard let data else { return finish(.unknown("GitHub's answer came back empty. Try again in a moment.")) }
                finish(UpdateCheck.parse(compare: data).map(CheckResult.available) ?? .upToDate)
            case 404?:
                finish(.unknown("This copy was built from a version that isn't on GitHub, so there's nothing to compare it with."))
            case 403?, 429?:
                finish(.unknown("GitHub is limiting requests right now. Try again in a little while."))
            case let code?:
                finish(.unknown("GitHub answered with an error (\(code)). Try again later."))
            case nil:
                finish(.unknown("Couldn't reach GitHub. Check your connection and try again."))
            }
        }.resume()
    }

    private func found(_ update: AvailableUpdate?) {
        switch state {
        case .updating, .installed: return
        default: break
        }
        guard let update else {
            state = .upToDate
            return
        }
        state = .available(update)
        if announced != update.latest {
            TransitionLog.append("update: \(update.count) new on GitHub, latest \(update.latest.prefix(7)), built from \(builtCommit?.prefix(7) ?? "?")")
            announced = update.latest
            onFound?(update)
        }
    }

    /// Puts the new version in place, then calls `done(true)` so the caller can relaunch it.
    func install(done: @escaping (Bool) -> Void) {
        guard let update, let script, canInstall, run == nil else { return done(false) }
        let run = UpdateRun(script: script, arguments: [Bundle.main.bundleURL.path, Self.folder.path], log: Self.logURL)
        self.run = run
        state = .updating(update, run.progress)
        TransitionLog.append("update: getting \(update.latest.prefix(7))")
        run.onProgress = { [weak self] in self?.state = .updating(update, $0) }
        run.start { [weak self] problem in
            TransitionLog.append(problem.map { "update: \($0) (see update.log)" } ?? "update: installed \(update.latest.prefix(7))")
            self?.run = nil
            self?.state = problem.map { .failed(update, $0) } ?? .installed(update)
            done(problem == nil)
        }
    }
}
#endif
