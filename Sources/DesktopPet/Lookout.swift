#if canImport(AppKit)
import AppKit
import CorgiCore

/// Asks macOS what's around the pet: the windows, how long ago you touched anything, which desktop you're on. The
/// window server can take most of a second to answer when it's busy (while you switch desktops, say), so the asking
/// happens on a queue of its own and the pet moves on with what it last saw.
final class Lookout: WindowListProvider {
    struct Sight {
        var windows: [WindowInfo] = []
        /// Seconds since any keyboard or mouse event.
        var idleSeconds: TimeInterval = 0
    }

    private(set) var latest = Sight()
    private let queue = DispatchQueue(label: "local.desktoppet.lookout", qos: .userInitiated)
    private let read: @Sendable (_ primaryHeight: CGFloat) -> Sight
    private let readDesktops: @Sendable () -> [String: Int]
    private var looking = false
    /// Something changed while it was looking, so what it's about to see may be old already.
    private var lookAgain = false

    init(read: @escaping @Sendable (CGFloat) -> Sight = Lookout.look, desktops: @escaping @Sendable () -> [String: Int] = Spaces.current) {
        self.read = read
        readDesktops = desktops
    }

    func visibleWindows() -> [WindowInfo] { latest.windows }

    /// Looks around and calls `seen` on the main thread once `latest` is up to date. Asked again while it's still
    /// looking, it looks once more afterwards.
    func look(seen: @escaping () -> Void) {
        guard !looking else {
            lookAgain = true
            return
        }
        guard let height = NSScreen.screens.first?.frame.height else { return }
        looking = true
        queue.async { [read] in
            let sight = TransitionLog.timed("the windows", over: 0.25) { read(height) }
            DispatchQueue.main.async {
                self.latest = sight
                self.looking = false
                seen()
                guard self.lookAgain else { return }
                self.lookAgain = false
                self.look(seen: seen)
            }
        }
    }

    /// Which desktop each display shows, answered on the main thread in the order it was asked.
    func desktops(_ seen: @escaping ([String: Int]) -> Void) {
        queue.async { [readDesktops] in
            let desktops = TransitionLog.timed("the desktops", over: 0.25, readDesktops)
            DispatchQueue.main.async { seen(desktops) }
        }
    }

    /// Normal windows on screen, front to back, and the idle time. Neither needs a permission.
    @Sendable static func look(primaryHeight: CGFloat) -> Sight {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        let own = ProcessInfo.processInfo.processIdentifier
        let windows = (list ?? []).compactMap { info -> WindowInfo? in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != own,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = info[kCGWindowNumber as String] as? Int,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  bounds.height >= 50
            else { return nil }
            return WindowInfo(id: id, frame: appKitRect(fromCGBounds: bounds, primaryScreenHeight: primaryHeight))
        }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        return Sight(windows: windows, idleSeconds: idle)
    }
}
#endif
