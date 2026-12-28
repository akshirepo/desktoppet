#if canImport(AppKit)
import CorgiCore
import Foundation
import IOKit.ps

/// Keeps an eye on the battery. macOS says when it changes, so there's no asking in between, and it needs no permission.
final class PowerWatch {
    /// Nil on a Mac without one.
    var battery: Battery? { pretended.flatMap { Date() < $0.until ? $0.battery : nil } ?? real }
    private var real: Battery?
    private var source: CFRunLoopSource?

    deinit { source.map { CFRunLoopRemoveSource(CFRunLoopGetMain(), $0, .commonModes) } }

    func start() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ me in
            me.map { Unmanaged<PowerWatch>.fromOpaque($0).takeUnretainedValue().look() }
        }, me)?.takeRetainedValue()
        source.map { CFRunLoopAddSource(CFRunLoopGetMain(), $0, .commonModes) }
        look()
    }

    private func look() { real = Self.read() }

    /// Debug: what the battery is like instead, for a while.
    private var pretended: (battery: Battery, until: Date)?
    func pretend(_ battery: Battery, for seconds: TimeInterval) { pretended = (battery, Date().addingTimeInterval(seconds)) }

    static func read() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return sources.lazy.compactMap { source -> Battery? in
            guard let it = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  it[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let left = it[kIOPSCurrentCapacityKey] as? Int, let full = it[kIOPSMaxCapacityKey] as? Int, full > 0 else { return nil }
            return Battery(percent: left * 100 / full, isPluggedIn: it[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }.first
    }
}
#endif
