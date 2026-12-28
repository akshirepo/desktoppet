#if canImport(AppKit)
import AppKit
import CorgiCore

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", icon: String? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if let icon { image = Doodles.menuIcon(icon) }
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}

struct PetMenuActions {
    /// Whose menu it is, when there's more than one it could be.
    var title: String?
    var feed: () -> Void
    var water: () -> Void
    var play: () -> Void
    var toggleChaseMe: () -> Void
    var chaseMeOn: Bool
    var bath: () -> Void
    /// Minutes left on the focus timer. Nil when it isn't running.
    var focusLeft: Int?
    var startFocus: (Int) -> Void
    var stopFocus: () -> Void
    var nap: () -> Void
    /// What it can do, how often it has tried, and nil for what it's too young for.
    var tricks: [(trick: Trick, tries: Int?)]
    var askForTrick: (Trick) -> Void
    /// What they can do together, when there are two of them out.
    var together: [Duo.Scene]
    var playTogether: (Duo.Scene) -> Void
    var stats: () -> Void
    var toggleDebug: () -> Void
    var debugOn: Bool
    var toggleLogin: () -> Void
    var loginOn: Bool
    var renames: [(title: String, action: () -> Void)]
    var toggleSounds: () -> Void
    var soundsOn: Bool
    var toggleAskForCare: () -> Void
    var askForCareOn: Bool
    /// The sign-in reminder's menu title, when one is set up.
    var signIn: String?
    var toggleSignIn: () -> Void
    var signInOn: Bool
    var bubbles: BubbleStyle
    var setBubbles: (BubbleStyle) -> Void
    /// The pets on the screen, the leading one first.
    var out: [Character]
    var canBeOut: ([Character]) -> Bool
    var setOut: ([Character]) -> Void
    var update: Updater.State
    var showUpdate: () -> Void
    var restartUpdated: () -> Void
    var checkForUpdates: () -> Void
}

enum PetMenu {
    static let updatingTag = 1

    static func updating(_ progress: UpdateProgress) -> String { "Updating… \(progress.percent)% (\(progress.step.words))" }

    static func populate(_ menu: NSMenu, _ a: PetMenuActions) {
        menu.removeAllItems()
        switch a.update {
        case .upToDate:
            break
        case .available(let u):
            addUpdateItem("Update Available (\(u.count) new)…", symbol: "arrow.down.circle.fill", to: menu, handler: a.showUpdate)
        case .updating(_, let progress):
            let item = NSMenuItem(title: updating(progress), action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.tag = updatingTag
            menu.addItem(item)
            menu.addItem(.separator())
        case .failed:
            addUpdateItem("The Update Didn't Work…", symbol: "exclamationmark.triangle.fill", to: menu, handler: a.showUpdate)
        case .installed:
            addUpdateItem("Restart to Finish the Update", symbol: "arrow.clockwise.circle.fill", to: menu, handler: a.restartUpdated)
        }
        if let title = a.title { menu.addItem(.sectionHeader(title: title)) }
        menu.addItem(ClosureMenuItem("Feed", icon: "feed", handler: a.feed))
        menu.addItem(ClosureMenuItem("Water", icon: "water", handler: a.water))
        menu.addItem(ClosureMenuItem("Play Ball", icon: "play", handler: a.play))
        let chase = ClosureMenuItem("Chase Me", icon: "resume", handler: a.toggleChaseMe)
        chase.state = a.chaseMeOn ? .on : .off
        menu.addItem(chase)
        menu.addItem(ClosureMenuItem("Bath", icon: "affection", handler: a.bath))
        menu.addItem(ClosureMenuItem("Nap", icon: "sleep", handler: a.nap))
        menu.addItem(tricksItem(a))
        if !a.together.isEmpty { menu.addItem(togetherItem(a)) }
        menu.addItem(.separator())
        menu.addItem(focusItem(a))
        menu.addItem(ClosureMenuItem("Stats…", icon: "settings", handler: a.stats))
        for rename in a.renames { menu.addItem(ClosureMenuItem(rename.title, handler: rename.action)) }
        let chars = NSMenuItem(title: "Character", action: nil, keyEquivalent: "")
        let charMenu = NSMenu()
        charMenu.autoenablesItems = false
        for choice in Character.allCases.map({ [$0] }) + [[a.out[0], a.out[0].friend]] {
            let item = ClosureMenuItem(choice.count == 1 ? choice[0].displayName : "Both") { a.setOut(choice) }
            item.image = choice.count == 1 ? Doodles.face(sheep: choice[0] == .sheep) : nil
            item.state = choice == a.out ? .on : .off
            item.isEnabled = a.canBeOut(choice)
            charMenu.addItem(item)
        }
        chars.submenu = charMenu
        menu.addItem(chars)
        let bubbles = NSMenuItem(title: "Speech Bubbles", action: nil, keyEquivalent: "")
        bubbles.submenu = bubbleMenu(a.bubbles, set: a.setBubbles)
        menu.addItem(bubbles)
        let sounds = ClosureMenuItem("Sounds", icon: a.soundsOn ? "sound-on" : "sound-off", handler: a.toggleSounds)
        sounds.state = a.soundsOn ? .on : .off
        menu.addItem(sounds)
        let care = ClosureMenuItem("Ask for Care", icon: "help", handler: a.toggleAskForCare)
        care.state = a.askForCareOn ? .on : .off
        menu.addItem(care)
        if let title = a.signIn {
            let item = ClosureMenuItem(title, handler: a.toggleSignIn)
            item.image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "Sign-in")
            item.state = a.signInOn ? .on : .off
            menu.addItem(item)
        }
        // A developer aid: only there when the menu is opened with Option held (or while it's switched on).
        if a.debugOn || NSEvent.modifierFlags.contains(.option) {
            let debug = ClosureMenuItem("Debug Overlay", handler: a.toggleDebug)
            debug.state = a.debugOn ? .on : .off
            menu.addItem(debug)
        }
        menu.addItem(.separator())
        let check = ClosureMenuItem("Check for Updates…", handler: a.checkForUpdates)
        switch a.update {
        case .updating, .installed: check.isEnabled = false
        default: break
        }
        menu.addItem(check)
        let login = ClosureMenuItem("Launch at Login", handler: a.toggleLogin)
        login.state = a.loginOn ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = Doodles.menuIcon("quit")
        menu.addItem(quit)
    }

    /// Each trick with the sign for it and how well it knows it. Pick one and it has a go.
    private static func tricksItem(_ a: PetMenuActions) -> NSMenuItem {
        let item = NSMenuItem(title: "Tricks", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "star", accessibilityDescription: "Tricks")
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (trick, tries) in a.tricks {
            let it = ClosureMenuItem(trick.name) { a.askForTrick(trick) }
            if #available(macOS 14.4, *) { it.subtitle = trick.sign } else { it.toolTip = trick.sign }
            it.isEnabled = tries != nil
            let stars = tries.map { Trick.stars(tries: $0) } ?? 0
            it.badge = NSMenuItemBadge(string: tries == nil ? "Level \(trick.level)"
                : String(repeating: "★", count: stars) + String(repeating: "☆", count: 3 - stars))
            menu.addItem(it)
        }
        item.submenu = menu
        return item
    }

    private static func togetherItem(_ a: PetMenuActions) -> NSMenuItem {
        let item = NSMenuItem(title: "Together", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "heart", accessibilityDescription: "Together")
        let menu = NSMenu()
        for scene in a.together { menu.addItem(ClosureMenuItem(scene.title) { a.playTogether(scene) }) }
        item.submenu = menu
        return item
    }

    private static func focusItem(_ a: PetMenuActions) -> NSMenuItem {
        let item = NSMenuItem(title: a.focusLeft.map { "Focus Timer (\($0) min left)" } ?? "Focus Timer", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Focus timer")
        item.state = a.focusLeft == nil ? .off : .on
        let menu = NSMenu()
        for minutes in Focus.lengths { menu.addItem(ClosureMenuItem("\(minutes) Minutes") { a.startFocus(minutes) }) }
        if a.focusLeft != nil {
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem("Stop", handler: a.stopFocus))
        }
        item.submenu = menu
        return item
    }

    private static func addUpdateItem(_ title: String, symbol: String, to menu: NSMenu, handler: @escaping () -> Void) {
        let item = ClosureMenuItem(title, handler: handler)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Update")
        menu.addItem(item)
        menu.addItem(.separator())
    }

    /// Each theme with a little bubble in its colors, each font in its own letters.
    static func bubbleMenu(_ style: BubbleStyle, set: @escaping (BubbleStyle) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Theme"))
        for theme in BubbleTheme.allCases {
            let item = ClosureMenuItem(theme.displayName) { set(BubbleStyle(theme: theme, font: style.font)) }
            item.image = Bubbles.swatch(theme)
            item.state = theme == style.theme ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.sectionHeader(title: "Font"))
        for font in BubbleFont.allCases {
            let item = ClosureMenuItem(font.family) { set(BubbleStyle(theme: style.theme, font: font)) }
            item.attributedTitle = NSAttributedString(string: font.family, attributes: [.font: Bubbles.font(font, scale: 1.25)])
            item.state = font == style.font ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
}
#endif
