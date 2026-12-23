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
    var feed: () -> Void
    var water: () -> Void
    var play: () -> Void
    var toggleChaseMe: () -> Void
    var chaseMeOn: Bool
    var bath: () -> Void
    var nap: () -> Void
    var stats: () -> Void
    var toggleDebug: () -> Void
    var debugOn: Bool
    var toggleLogin: () -> Void
    var loginOn: Bool
    var rename: () -> Void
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
    var character: Character
    var characterAvailable: (Character) -> Bool
    var setCharacter: (Character) -> Void
    var update: Updater.State
    var showUpdate: () -> Void
    var showUpdateLog: () -> Void
    var checkForUpdates: () -> Void
}

enum PetMenu {
    static func populate(_ menu: NSMenu, _ a: PetMenuActions) {
        menu.removeAllItems()
        switch a.update {
        case .upToDate:
            break
        case .available(let u), .failed(let u):
            let item = ClosureMenuItem("Update Available (\(u.count) new)…", handler: a.showUpdate)
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: "Update")
            menu.addItem(item)
            if case .failed = a.update { menu.addItem(ClosureMenuItem("Update Failed: Show Log", handler: a.showUpdateLog)) }
            menu.addItem(.separator())
        case .updating:
            let item = NSMenuItem(title: "Updating…", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(.separator())
        }
        menu.addItem(ClosureMenuItem("Feed", icon: "feed", handler: a.feed))
        menu.addItem(ClosureMenuItem("Water", icon: "water", handler: a.water))
        menu.addItem(ClosureMenuItem("Play Ball", icon: "play", handler: a.play))
        let chase = ClosureMenuItem("Chase Me", icon: "resume", handler: a.toggleChaseMe)
        chase.state = a.chaseMeOn ? .on : .off
        menu.addItem(chase)
        menu.addItem(ClosureMenuItem("Bath", icon: "affection", handler: a.bath))
        menu.addItem(ClosureMenuItem("Nap", icon: "sleep", handler: a.nap))
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Stats…", icon: "settings", handler: a.stats))
        menu.addItem(ClosureMenuItem("Rename…", handler: a.rename))
        let chars = NSMenuItem(title: "Character", action: nil, keyEquivalent: "")
        let charMenu = NSMenu()
        charMenu.autoenablesItems = false
        for c in Character.allCases {
            let item = ClosureMenuItem(c.displayName) { a.setCharacter(c) }
            item.image = Doodles.face(sheep: c == .sheep)
            item.state = c == a.character ? .on : .off
            item.isEnabled = a.characterAvailable(c)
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
        if case .updating = a.update { check.isEnabled = false }
        menu.addItem(check)
        let login = ClosureMenuItem("Launch at Login", handler: a.toggleLogin)
        login.state = a.loginOn ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = Doodles.menuIcon("quit")
        menu.addItem(quit)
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
