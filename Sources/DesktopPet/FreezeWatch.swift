#if canImport(AppKit)
import Darwin
import Foundation
import QuartzCore

/// Finds out what the app is stuck in when the pet freezes. Off unless there's a file called `watch-freezes` in
/// ~/Library/Logs/DesktopPet when it starts. A second thread looks ten times a second whether the pet still ticks. Once
/// it hasn't for a fifth of a second, it reads which calls the main thread is in and writes their names to the log.
final class FreezeWatch: @unchecked Sendable {
    private static let late: TimeInterval = 0.2, depth = 40
    private let thread = mach_thread_self()
    private let stack: ClosedRange<UInt>
    private let lock = NSLock()
    private var beat = CACurrentMediaTime()
    private var told = false
    private let queue = DispatchQueue(label: "DesktopPet.FreezeWatch", qos: .userInteractive)
    private var timer: DispatchSourceTimer?

    private let report: @Sendable (String) -> Void

    static func ifAskedFor() -> FreezeWatch? {
        let wish = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DesktopPet/watch-freezes")
        guard FileManager.default.fileExists(atPath: wish.path) else { return nil }
        TransitionLog.append("watching for freezes")
        return FreezeWatch { TransitionLog.append($0) }
    }

    /// Call on the main thread; that's the one it watches.
    init(report: @escaping @Sendable (String) -> Void) {
        self.report = report
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        stack = top - UInt(pthread_get_stacksize_np(pthread_self()))...top - 16
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in self?.look() }
        t.resume()
        timer = t
    }

    func tick() {
        lock.lock()
        beat = CACurrentMediaTime()
        told = false
        lock.unlock()
    }

    /// The pet stops ticking on purpose (the screen is off): nothing to tell until the next tick.
    func pause() {
        lock.lock()
        told = true
        lock.unlock()
    }

    private func look() {
        lock.lock()
        let stuck = CACurrentMediaTime() - beat
        let tell = stuck > Self.late && !told
        if tell { told = true }
        lock.unlock()
        guard tell else { return }
        let calls = mainThreadCalls().map(Self.name)
        report("frozen for \(Int(stuck * 1000))ms in " + calls.joined(separator: " < "))
    }

    /// Return addresses, innermost first. Nothing here may allocate while the main thread is stopped: it could be
    /// holding the lock that takes.
    private func mainThreadCalls() -> [UInt] {
        #if arch(arm64)
        var found = [UInt](repeating: 0, count: Self.depth), n = 0
        var state = arm_thread_state64_t()
        var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let bits: UInt = 0x0000_7fff_ffff_ffff      // without the pointer's signature
        found.withUnsafeMutableBufferPointer { out in
            guard thread_suspend(thread) == KERN_SUCCESS else { return }
            defer { thread_resume(thread) }
            let ok = withUnsafeMutablePointer(to: &state) {
                $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) {
                    thread_get_state(thread, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &size)
                }
            }
            guard ok == KERN_SUCCESS else { return }
            out[0] = UInt(state.__pc) & bits
            out[1] = UInt(state.__lr) & bits
            n = 2
            var frame = UInt(state.__fp)
            while n < out.count, stack.contains(frame), frame % 8 == 0,
                  let at = UnsafePointer<UInt>(bitPattern: frame) {
                out[n] = at[1] & bits
                n += 1
                guard at[0] > frame else { break }
                frame = at[0]
            }
        }
        return Array(found.prefix(n))
        #else
        return []
        #endif
    }

    private static func name(_ address: UInt) -> String {
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 else { return "?" }
        let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "" } ?? ""
        return image + ":" + (info.dli_sname.map { String(cString: $0) } ?? String(address, radix: 16))
    }
}
#endif
