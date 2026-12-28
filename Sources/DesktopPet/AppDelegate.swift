#if canImport(AppKit)
import AppKit
import CorgiCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    /// The active pet's own save file (needs, level, together-since).
    private(set) var store: StateStore!
    var needs: NeedsEngine!
    let profileStore = ProfileStore(directory: StateStore.defaultDirectory)
    var profile = PetProfile()
    var controller: PetController!
    var awaySeconds: TimeInterval = 0
    private var saveTimer: Timer?
    private var signInTimer: Timer?
    private var popover: NSPopover?
    let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        StateStore.migrateAppFolder()          // settings from when the app was called DesktopCorgi
        profile = profileStore.load()
        StateStore.migrateLegacy(in: StateStore.defaultDirectory, to: profile.character)
        store = StateStore(directory: StateStore.defaultDirectory, character: profile.character)
        var loaded: NeedsState?
        do {
            loaded = try store.load()
        } catch {
            NSLog("DesktopPet: state file was corrupt, starting fresh: \(error)")
        }
        needs = NeedsEngine(state: loaded ?? .fresh(at: Date()), clock: SystemClock())
        if loaded != nil { awaySeconds = needs.catchUpOffline() }

        installEditMenu()
        controller = PetController(needs: needs, backend: makeBackend())
        controller.applyProfile(profile)
        controller.mind.launched(after: awaySeconds)
        if let focus = profile.focus { _ = controller.mind.startFocus(focus, settles: false) }
        controller.start()
        if profile.launchAtLogin {
            LoginItem.apply(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { LoginItem.askForApprovalIfNeeded() }
        }
        if !profile.askedForName {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self else { return }
                self.profile.askedForName = true
                self.saveProfile()
                self.promptRename(firstTime: true)
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        controller.onRightClick = { [weak self] event, view in
            guard let self else { return }
            let popup = NSMenu()
            PetMenu.populate(popup, self.makeMenuActions())
            NSMenu.popUpContextMenu(popup, with: event, for: view)
        }

        updater.onChange = { [weak self] in self?.showBadges() }
        updater.onFound = { [weak self] _ in self?.controller.announce("I have an update! It's in my menu") }
        updater.start()
        controller.onCheckForUpdates = { [weak self] in self?.checkForUpdates(quietly: true) }
        if CommandLine.arguments.contains(Self.updatedFlag) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.controller.announce("All updated!") }
        }
        // `DesktopPet --update-now`: check straight away and install what's found, without the dialog.
        if CommandLine.arguments.contains("--update-now") {
            updater.onFound = { [weak self] _ in self?.installUpdate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.updater.check() }
        }

        checkSignIn()
        signInTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.checkSignIn()
            self?.keepFocus()
        }

        save()
        saveTimer = Timer.scheduledTimer(timeInterval: 60, target: self, selector: #selector(saveTimerFired),
                                         userInfo: nil, repeats: true)
    }

    /// A pack in ~/Library/Application Support/DesktopPet overrides the art bundled in the app.
    static func packURL(for profile: PetProfile) -> URL {
        let custom = StateStore.defaultDirectory.appendingPathComponent(profile.packFolderName)
        if FileManager.default.fileExists(atPath: custom.appendingPathComponent("manifest.json").path) { return custom }
        return Resources.url("Packs/\(profile.packFolderName)") ?? custom
    }

    static func packExists(for profile: PetProfile) -> Bool {
        FileManager.default.fileExists(atPath: packURL(for: profile).appendingPathComponent("manifest.json").path)
    }

    static func canUse(_ profile: PetProfile) -> Bool { packExists(for: profile) }

    /// The chosen pet's art, falling back to the bundled corgi if a custom pack is broken.
    func makeBackend() -> AnimationBackend {
        for candidate in [profile, PetProfile(character: .corgi)] {
            do {
                return try FrameSequenceBackend(packURL: Self.packURL(for: candidate),
                                                shows: StateStore.defaultDirectory.appendingPathComponent("TV"))
            } catch {
                NSLog("DesktopPet: could not load \(candidate.packFolderName): \(error)")
            }
        }
        fatalError("DesktopPet: no pet art found; build the app with scripts/bundle.sh so the packs are included")
    }

    func applicationWillTerminate(_ notification: Notification) {
        save()
    }

    @objc private func saveTimerFired() { save() }

    func save() {
        needs.markSaved()
        do { try store.save(needs.state) } catch { NSLog("DesktopPet: save failed: \(error)") }
    }

    func saveProfile() {
        do { try profileStore.save(profile) } catch { NSLog("DesktopPet: profile save failed: \(error)") }
    }

    /// The backend is fixed for the life of the controller, so a new character saves and relaunches the app.
    func switchCharacter(to character: Character) {
        var next = profile
        next.character = character
        guard character != profile.character, Self.canUse(next) else { return }
        updateProfile { $0.character = character }
        relaunch()
    }

    private func relaunch(arguments: [String] = []) {
        save()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = arguments
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            DispatchQueue.main.async {
                if let error {
                    TransitionLog.append("couldn't start itself again, so it takes effect on the next launch: \(error)")
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// Looks up when the sign-in set up in `signin.json` ends. Reads both files again each time, so signing in or
    /// changing the setup needs no restart.
    private func checkSignIn() {
        let config = SignInConfig.load(from: StateStore.defaultDirectory)
        controller.signInName = config?.name
        controller.mind.signIn.setMinutes(config?.minutes)
        controller.mind.signIn.see(expires: config?.expiry(), at: Date())
        showBadges()
    }

    /// The focus timer is saved while it runs, so a restart (an update, the other pet) doesn't lose it.
    private func keepFocus() {
        guard profile.focus != controller.mind.focus else { return }
        profile.focus = controller.mind.focus
        saveProfile()
        showBadges()
    }

    /// Minutes left on the focus timer, while it's running.
    private var focusLeft: Int? {
        guard controller.mind.isFocusing else { return nil }
        return controller.mind.focus?.minutesLeft(at: Date())
    }

    /// Time left on the sign-in, for the menu. Nil when none is set up.
    private var signInStatus: String? {
        guard let name = controller.signInName else { return nil }
        guard let left = controller.mind.signIn.expires?.timeIntervalSinceNow, left > 0 else { return "\(name) Reminder (signed out)" }
        return "\(name) Reminder (\(SignInReminder.words(for: left)) left)"
    }

    /// Which face the menu bar shows. Nil before there is one.
    private var faceAsleep: Bool?

    /// The menu bar icon: its face, eyes closed while it sleeps, and little marks next to that: the minutes left on the
    /// focus timer, an arrow while an update is waiting, an hourglass while a sign-in is about to end.
    private func showBadges() {
        guard let button = statusItem?.button else { return }
        let asleep = controller.brain.current.countsAsSleep
        if faceAsleep != asleep {
            faceAsleep = asleep
            button.image = Doodles.face(sheep: profile.character == .sheep, asleep: asleep)
        }
        let ending = profile.signInReminder ? controller.mind.signIn.stage(at: Date()) : nil
        var arrow = ("↓", "update available")
        if case .updating(_, let progress) = updater.state {
            arrow = ("↓\(progress.percent)%", "updating")
            // The menu may be open: its line counts along.
            statusItem.menu?.item(withTag: PetMenu.updatingTag)?.title = PetMenu.updating(progress)
        }
        let left = focusLeft ?? 0
        let marks = [(left > 0, "\(left)m", "\(left) minutes of focus left"),
                     (updater.update != nil, arrow.0, arrow.1),
                     (ending == .soon || ending == .last, "⏳", "\(controller.signInName ?? "sign-in") is about to run out")].filter(\.0)
        let base = button.image == nil ? (profile.character == .sheep ? "🐑" : "🐶") : ""
        button.title = base + marks.map(\.1).joined(separator: " ")
        button.imagePosition = .imageLeading
        button.toolTip = marks.isEmpty ? nil : "DesktopPet: " + marks.map(\.2).joined(separator: ", ")
    }

    private func installUpdate() {
        guard updater.canInstall else { return }
        controller.announce("Getting my update. I'll be right back!")
        updater.install { [weak self] ok in
            if ok { self?.relaunchUpdated() } else { self?.controller.announce("The update didn't work. My menu says why") }
        }
    }

    private static let updatedFlag = "--updated"

    private func relaunchUpdated() {
        relaunch(arguments: [Self.updatedFlag])
    }

    /// "Check for Updates…": asks GitHub now and says what it found. `quietly` only writes it to the log.
    func checkForUpdates(quietly: Bool = false) {
        updater.check { [weak self] result in
            guard let self else { return }
            let version = self.updater.builtCommit.map { String($0.prefix(7)) } ?? "unknown"
            let title: String, detail: String
            switch result {
            case .available(let u):
                TransitionLog.append("update check: \(u.count) new, latest \(u.latest.prefix(7))")
                if !quietly { self.showUpdate() }
                return
            case .upToDate:
                (title, detail) = ("DesktopPet is up to date", "You have the newest version (\(version)).")
            case .unknown(let why):
                (title, detail) = ("Couldn't check for updates", why)
            }
            TransitionLog.append("update check: \(title). \(detail)")
            guard !quietly else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    func showUpdate() {
        guard let u = updater.update else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        enum Choice { case install, changes, log, later }
        var choices: [Choice] = []
        if case .failed(_, let problem) = updater.state {
            alert.messageText = "The update didn't work"
            alert.informativeText = problem.words
            alert.addButton(withTitle: "Try Again")
            alert.addButton(withTitle: "Show Log")
            choices = [.install, .log]
        } else {
            alert.messageText = u.count == 1 ? "There's an update for DesktopPet" : "There are \(u.count) updates for DesktopPet"
            let shown = u.titles.prefix(8).map { "• \($0)" }
            alert.informativeText = (shown + (u.titles.count > 8 ? ["and \(u.titles.count - 8) more"] : [])).joined(separator: "\n")
            if updater.canInstall {
                alert.addButton(withTitle: "Update and Restart")
                choices.append(.install)
            } else {
                alert.informativeText += "\n\nThis copy can't replace itself where it is. Move it to Applications, or pull and rebuild it yourself."
            }
            alert.addButton(withTitle: "See Changes")
            choices.append(.changes)
        }
        alert.addButton(withTitle: "Later")
        choices.append(.later)
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        switch choices.indices.contains(index) ? choices[index] : .later {
        case .install:
            installUpdate()
        case .changes:
            NSWorkspace.shared.open(Updater.changesURL)
        case .log:
            NSWorkspace.shared.open(Updater.logURL)
        case .later:
            break
        }
    }

    func updateProfile(_ change: (inout PetProfile) -> Void) {
        change(&profile)
        controller.applyProfile(profile)
        saveProfile()
    }

    /// An accessory app has no visible menu bar, but without an Edit menu Cmd-C/V/X/A/Z do nothing in the rename field.
    private func installEditMenu() {
        let main = NSMenu()
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    /// NSAlert with a text field. OK renames; Later keeps the current name.
    func promptRename(firstTime: Bool) {
        let alert = NSAlert()
        let kind = profile.character.displayName.lowercased()
        alert.messageText = firstTime ? "Say hi to your new \(kind)!" : "Rename your \(kind)"
        alert.informativeText = firstTime ? "What should we call them? You can change it later from the menu."
            : "Pick a new name (up to \(PetProfile.maxNameLength) characters)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = profile.name
        field.placeholderString = profile.character.displayName
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Later")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        updateProfile { $0.rename(to: field.stringValue) }
    }

    func showStats() {
        guard let button = statusItem.button else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.contentViewController = NSHostingController(rootView: StatsView(state: needs.state, title: profile.statsTitle(level: needs.level)))
        NSApp.activate()
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = p
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        PetMenu.populate(menu, makeMenuActions())
    }

    func makeMenuActions() -> PetMenuActions {
        let current = profile
        return PetMenuActions(
            feed: { [weak self] in self?.controller.feed() },
            water: { [weak self] in self?.controller.drink() },
            play: { [weak self] in self?.controller.playBall() },
            toggleChaseMe: { [weak self] in
                guard let c = self?.controller else { return }
                c.setChaseMe(!c.chaseMe)
            },
            chaseMeOn: controller.chaseMe,
            bath: { [weak self] in self?.controller.bath() },
            focusLeft: focusLeft,
            startFocus: { [weak self] minutes in
                self?.controller.startFocus(minutes: minutes)
                self?.keepFocus()
            },
            stopFocus: { [weak self] in
                self?.controller.mind.stopFocus()
                self?.keepFocus()
            },
            nap: { [weak self] in self?.controller.nap() },
            stats: { [weak self] in DispatchQueue.main.async { self?.showStats() } },
            toggleDebug: { [weak self] in self?.controller.debug.enabled.toggle() },
            debugOn: controller.debug.enabled,
            toggleLogin: { [weak self] in
                guard let self else { return }
                self.updateProfile { $0.launchAtLogin.toggle() }
                LoginItem.apply(self.profile.launchAtLogin)
                if self.profile.launchAtLogin { DispatchQueue.main.async { LoginItem.askForApprovalIfNeeded() } }
            },
            loginOn: profile.launchAtLogin,
            rename: { [weak self] in DispatchQueue.main.async { self?.promptRename(firstTime: false) } },
            toggleSounds: { [weak self] in self?.updateProfile { $0.soundsOn.toggle() } },
            soundsOn: profile.soundsOn,
            toggleAskForCare: { [weak self] in self?.updateProfile { $0.askForCare.toggle() } },
            askForCareOn: profile.askForCare,
            signIn: signInStatus,
            toggleSignIn: { [weak self] in
                self?.updateProfile { $0.signInReminder.toggle() }
                self?.showBadges()
            },
            signInOn: profile.signInReminder,
            bubbles: profile.bubbles,
            setBubbles: { [weak self] style in
                self?.updateProfile { $0.bubbles = style }
                self?.controller.say(mood: "newLook")
            },
            character: profile.character,
            characterAvailable: { c in
                var p = current
                p.character = c
                return AppDelegate.canUse(p)
            },
            setCharacter: { [weak self] c in DispatchQueue.main.async { self?.switchCharacter(to: c) } },
            update: updater.state,
            showUpdate: { [weak self] in DispatchQueue.main.async { self?.showUpdate() } },
            restartUpdated: { [weak self] in self?.relaunchUpdated() },
            checkForUpdates: { [weak self] in DispatchQueue.main.async { self?.checkForUpdates() } }
        )
    }
}
#endif
