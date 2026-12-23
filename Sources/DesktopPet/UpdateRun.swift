#if canImport(AppKit)
import CorgiCore
import Foundation

/// Runs `update.sh` and follows it. The script writes to the log and this reads along there, so the log is complete
/// and the script gets to finish even when the app quits meanwhile. One that goes quiet for `patience` is called off.
final class UpdateRun {
    private(set) var progress = UpdateProgress()
    var onProgress: ((UpdateProgress) -> Void)?

    private let process = Process()
    private let log: URL
    private let patience: TimeInterval
    private var reader: FileHandle?
    private var timer: Timer?
    private var line = Data()
    private var lastWord = Date()
    private var calledOff = false

    init(script: URL, arguments: [String], log: URL, patience: TimeInterval = 5 * 60) {
        self.log = log
        self.patience = patience
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path] + arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = env
    }

    /// `done` gets nil when it worked. Everything is called on the main thread.
    func start(done: @escaping (UpdateProblem?) -> Void) {
        let fm = FileManager.default
        try? fm.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: log.path, contents: nil)     // the last update is the one worth reading about
        guard let writer = try? FileHandle(forWritingTo: log) else { return done(.couldNotStart) }
        reader = try? FileHandle(forReadingFrom: log)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = writer
        process.standardError = writer
        process.terminationHandler = { [weak self] p in
            DispatchQueue.main.async {
                guard let self else { return }
                self.readOn()
                self.timer?.invalidate()
                try? self.reader?.close()
                let worked = p.terminationReason == .exit && p.terminationStatus == 0 && self.progress.step == .done
                done(worked ? nil : self.calledOff ? .stuck(self.progress.step) : .failed(self.progress.step))
            }
        }
        do { try process.run() } catch {
            try? writer.write(contentsOf: Data("couldn't start: \(error)\n".utf8))
            return done(.couldNotStart)
        }
        try? writer.close()
        lastWord = Date()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(t, forMode: .common)              // also while the menu is open
        timer = t
    }

    private func look() {
        readOn()
        guard Date().timeIntervalSince(lastWord) > patience, process.isRunning, !calledOff else { return }
        calledOff = true
        // Its children too: it's one of them that hangs.
        let pid = process.processIdentifier, group = getpgid(pid) == pid ? -pid : pid
        kill(group, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [process] in
            if process.isRunning { kill(group, SIGKILL) }
        }
    }

    /// git rewrites its progress line over and over, so a carriage return ends a line too.
    private func readOn() {
        guard let new = try? reader?.readToEnd(), !new.isEmpty else { return }
        lastWord = Date()
        var moved = false
        for byte in new {
            guard byte == 10 || byte == 13 else {
                line.append(byte)
                continue
            }
            if progress.read(String(decoding: line, as: UTF8.self)) { moved = true }
            line.removeAll()
        }
        if moved { onProgress?(progress) }
    }
}
#endif
