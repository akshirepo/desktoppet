#if canImport(AppKit)
import AppKit
import CorgiCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    let profileStore = ProfileStore(directory: StateStore.defaultDirectory)
    var profile = PetProfile()
    let household = Household()
    /// The pets that are out, the leading one first.
    private(set) var residents: [Resident] = []
    /// The one that tells you things: an update, your sign-in, the focus timer.
    var lead: PetController { residents[0].pet }
    private var saveTimer: Timer?
    private var signInTimer: Timer?
    private var popover: NSPopover?
    let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        StateStore.migrateAppFolder()          // settings from when the app was called DesktopCorgi
        profile = profileStore.load()
        StateStore.migrateLegacy(in: StateStore.defaultDirectory, to: profile.character)
        installEditMenu()
        bringOut(profile.out)
        household.start()
        if profile.launchAtLogin {
            LoginItem.apply(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { LoginItem.askForApprovalIfNeeded() }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        household.onRightClick = { [weak self] pet, event, view in
            guard let self, let clicked = self.residents.first(where: { $0.pet === pet }) else { return }
            let popup = NSMenu()
            PetMenu.populate(popup, self.makeMenuActions(for: [clicked]))
            NSMenu.popUpContextMenu(popup, with: event, for: view)
        }

        updater.onChange = { [weak self] in self?.showBadges() }
        updater.onFound = { [weak self] _ in self?.lead.announce("I have an update! It's in my menu") }
        updater.start()
        household.onCheckForUpdates = { [weak self] in self?.checkForUpdates(quietly: true) }
        if CommandLine.arguments.contains(Self.updatedFlag) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.lead.announce("All updated!") }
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

    func applicationWillTerminate(_ notification: Notification) {
        save()
    }

    @objc private func saveTimerFired() { save() }

    func save() { residents.forEach { $0.save() } }

    func saveProfile() {
        do { try profileStore.save(profile) } catch { NSLog("DesktopPet: profile save failed: \(error)") }
    }

    /// Puts these pets on the screen, the leading one first, and the others away.
    func bringOut(_ characters: [Character]) {
        for old in residents where !characters.contains(old.character) {
            old.save()
            household.remove(old.pet)
        }
        let staying = residents.filter { characters.contains($0.character) }
        // One at a time: the next one looks for a place beside those that are there.
        residents = characters.map { c in
            if let there = staying.first(where: { $0.character == c }) { return there }
            let new = Resident(c, in: household)
            new.pet.applyProfile(profile)
            new.pet.mind.launched(after: new.awaySeconds)
            household.add(new.pet)
            askForName(of: c)
            return new
        }
        household.lead(with: lead)
        if let focus = profile.focus, lead.mind.focus == nil { _ = lead.mind.startFocus(focus, settles: false) }
        // The menu still holds on to the ones that have gone.
        DispatchQueue.main.async { [weak self] in self?.statusItem.menu.map { self?.menuNeedsUpdate($0) } }
    }

    /// The first time a pet is out, once you've had a moment to look at it.
    private func askForName(of character: Character) {
        guard !profile.askedForName(of: character) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.profile.out.contains(character), !self.profile.askedForName(of: character) else { return }
            self.updateProfile { $0.askedForName(of: character, true) }
            self.promptRename(character, firstTime: true)
        }
    }

    /// Which pets are out, from the menu.
    func setOut(_ characters: [Character]) {
        guard characters != profile.out, characters.allSatisfy(Resident.hasArt) else { return }
        updateProfile { $0.out = characters }
        bringOut(characters)
        faceAsleep = nil
        checkSignIn()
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
        lead.signInName = config?.name
        lead.mind.signIn.setMinutes(config?.minutes)
        lead.mind.signIn.see(expires: config?.expiry(), at: Date())
        showBadges()
    }

    /// The focus timer is saved while it runs, so a restart (an update, the other pet) doesn't lose it.
    private func keepFocus() {
        guard profile.focus != lead.mind.focus else { return }
        profile.focus = lead.mind.focus
        saveProfile()
        showBadges()
    }

    /// Minutes left on the focus timer, while it's running.
    private var focusLeft: Int? {
        guard lead.mind.isFocusing else { return nil }
        return lead.mind.focus?.minutesLeft(at: Date())
    }

    /// Time left on the sign-in, for the menu. Nil when none is set up.
    private var signInStatus: String? {
        guard let name = lead.signInName else { return nil }
        guard let left = lead.mind.signIn.expires?.timeIntervalSinceNow, left > 0 else { return "\(name) Reminder (signed out)" }
        return "\(name) Reminder (\(SignInReminder.words(for: left)) left)"
    }

    /// Which face the menu bar shows. Nil before there is one.
    private var faceAsleep: Bool?

    /// The menu bar icon: its face, eyes closed while it sleeps, and little marks next to that: the minutes left on the
    /// focus timer, an arrow while an update is waiting, an hourglass while a sign-in is about to end.
    private func showBadges() {
        guard let button = statusItem?.button else { return }
        let asleep = residents.allSatisfy { $0.pet.brain.current.countsAsSleep }
        if faceAsleep != asleep {
            faceAsleep = asleep
            button.image = Doodles.face(sheep: profile.character == .sheep, asleep: asleep)
        }
        let ending = profile.signInReminder ? lead.mind.signIn.stage(at: Date()) : nil
        var arrow = ("↓", "update available")
        if case .updating(_, let progress) = updater.state {
            arrow = ("↓\(progress.percent)%", "updating")
            // The menu may be open: its line counts along.
            statusItem.menu?.item(withTag: PetMenu.updatingTag)?.title = PetMenu.updating(progress)
        }
        let left = focusLeft ?? 0
        let marks = [(left > 0, "\(left)m", "\(left) minutes of focus left"),
                     (updater.update != nil, arrow.0, arrow.1),
                     (ending == .soon || ending == .last, "⏳", "\(lead.signInName ?? "sign-in") is about to run out")].filter(\.0)
        let base = button.image == nil ? (profile.character == .sheep ? "🐑" : "🐶") : ""
        button.title = base + marks.map(\.1).joined(separator: " ")
        button.imagePosition = .imageLeading
        button.toolTip = marks.isEmpty ? nil : "DesktopPet: " + marks.map(\.2).joined(separator: ", ")
    }

    private func installUpdate() {
        guard updater.canInstall else { return }
        lead.announce("Getting my update. I'll be right back!")
        updater.install { [weak self] ok in
            if ok { self?.relaunchUpdated() } else { self?.lead.announce("The update didn't work. My menu says why") }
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
        residents.forEach { $0.pet.applyProfile(profile) }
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
    func promptRename(_ pet: Character, firstTime: Bool) {
        let alert = NSAlert()
        let kind = pet.displayName.lowercased()
        alert.messageText = firstTime ? "Say hi to your new \(kind)!" : "Rename your \(kind)"
        alert.informativeText = firstTime ? "What should we call them? You can change it later from the menu."
            : "Pick a new name (up to \(PetProfile.maxNameLength) characters)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = profile.name(of: pet)
        field.placeholderString = pet.displayName
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Later")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        updateProfile { $0.rename(pet, to: field.stringValue) }
    }

    func showStats(of pets: [Resident]) {
        guard let button = statusItem.button else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.contentViewController = NSHostingController(rootView: StatsView(pets: pets.map {
            .init(name: profile.name(of: $0.character), level: $0.needs.level, state: $0.needs.state)
        }))
        NSApp.activate()
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = p
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        PetMenu.populate(menu, makeMenuActions(for: residents))
    }

    /// The menu for these pets: all that are out from the menu bar, the one you clicked from a right click.
    func makeMenuActions(for those: [Resident]) -> PetMenuActions {
        let pets = those.map(\.pet)
        func each(_ act: @escaping (PetController) -> Void) -> () -> Void { { pets.forEach(act) } }
        let chasing = pets.allSatisfy(\.chaseMe)
        return PetMenuActions(
            title: those.count == 1 && residents.count > 1 ? profile.name(of: those[0].character) : nil,
            feed: each { $0.feed() },
            water: each { $0.drink() },
            play: each { $0.playBall() },
            toggleChaseMe: each { $0.setChaseMe(!chasing) },
            chaseMeOn: chasing,
            bath: each { $0.bath() },
            focusLeft: focusLeft,
            startFocus: { [weak self] minutes in
                self?.lead.startFocus(minutes: minutes)
                self?.keepFocus()
            },
            stopFocus: { [weak self] in
                self?.lead.mind.stopFocus()
                self?.keepFocus()
            },
            nap: each { $0.nap() },
            tricks: Trick.allCases.map { trick in
                (trick, those.filter { $0.needs.level >= trick.level }.map { $0.needs.tries(of: trick) }.max())
            },
            askForTrick: { trick in
                for pet in pets { pet.wish(for: trick) }
            },
            together: household.together,
            playTogether: { [weak self] in self?.household.play($0) },
            stats: { [weak self] in DispatchQueue.main.async { self?.showStats(of: those) } },
            toggleDebug: { [weak self] in self?.household.debug.enabled.toggle() },
            debugOn: household.debug.enabled,
            toggleLogin: { [weak self] in
                guard let self else { return }
                self.updateProfile { $0.launchAtLogin.toggle() }
                LoginItem.apply(self.profile.launchAtLogin)
                if self.profile.launchAtLogin { DispatchQueue.main.async { LoginItem.askForApprovalIfNeeded() } }
            },
            loginOn: profile.launchAtLogin,
            renames: those.map { one in
                (those.count == 1 ? "Rename…" : "Rename \(profile.name(of: one.character))…",
                 { [weak self] in DispatchQueue.main.async { self?.promptRename(one.character, firstTime: false) } })
            },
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
                (pets.first ?? self?.lead)?.say(mood: "newLook")
            },
            out: profile.out,
            canBeOut: { $0.allSatisfy(Resident.hasArt) },
            setOut: { [weak self] pets in DispatchQueue.main.async { self?.setOut(pets) } },
            update: updater.state,
            showUpdate: { [weak self] in DispatchQueue.main.async { self?.showUpdate() } },
            restartUpdated: { [weak self] in self?.relaunchUpdated() },
            checkForUpdates: { [weak self] in DispatchQueue.main.async { self?.checkForUpdates() } }
        )
    }
}
#endif
