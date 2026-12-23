import Foundation

/// How far an update is, read from what `scripts/update.sh` prints: its own "@@" lines, git's percentages and the
/// compiler's counts.
public struct UpdateProgress: Equatable {
    public enum Step: String, CaseIterable {
        case tools, download, build, install, done

        /// Where in the whole update this step starts and ends.
        var span: ClosedRange<Double> {
            switch self {
            case .tools: return 0...0.01
            case .download: return 0.01...0.55
            case .build: return 0.55...0.95
            case .install: return 0.95...1
            case .done: return 1...1
            }
        }

        /// For the menu: "Updating… 43% (downloading)".
        public var words: String {
            switch self {
            case .tools: return "getting ready"
            case .download: return "downloading"
            case .build: return "building"
            case .install, .done: return "putting it in place"
            }
        }
    }

    public private(set) var step: Step = .tools
    /// 0 to 1 through the whole update. It never goes back.
    public private(set) var fraction = 0.0
    public var percent: Int { Int(fraction * 100) }

    public init() {}

    /// Takes in the next line. True when that moved it on.
    @discardableResult
    public mutating func read(_ line: String) -> Bool {
        let before = self
        let words = line.split(separator: " ")
        if words.first == "@@", let next = words.dropFirst().first.flatMap({ Step(rawValue: String($0)) }) {
            step = next
            advance(to: 0)
        } else if step == .download, let part = Self.received(line) {
            advance(to: part)
        } else if step == .build, let part = Self.compiled(line) {
            advance(to: part)
        }
        return self != before
    }

    private mutating func advance(to part: Double) {
        let span = step.span
        fraction = max(fraction, span.lowerBound + (span.upperBound - span.lowerBound) * min(max(part, 0), 1))
    }

    /// "Receiving objects:  43% (2072/4818), 45.11 MiB | 9.10 MiB/s"
    private static func received(_ line: String) -> Double? {
        guard line.hasPrefix("Receiving objects:"), let end = line.firstIndex(of: "%"),
              let percent = Double(line[..<end].dropFirst(18).trimmingCharacters(in: .whitespaces)) else { return nil }
        return percent / 100
    }

    /// "[12/85] Compiling CorgiCore Brain.swift", or "[12 / 85]" from newer compilers.
    private static func compiled(_ line: String) -> Double? {
        guard line.hasPrefix("["), let end = line.firstIndex(of: "]") else { return nil }
        let counts = line[line.index(after: line.startIndex)..<end].split(separator: "/")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard counts.count == 2, counts[1] > 0 else { return nil }
        return counts[0] / counts[1]
    }
}

/// Why an update stopped, in words for the person waiting for it.
public enum UpdateProblem: Equatable {
    /// It stopped with an error in this step.
    case failed(UpdateProgress.Step)
    /// Nothing happened for a long time in this step, so it was called off.
    case stuck(UpdateProgress.Step)
    case couldNotStart

    public var words: String {
        switch self {
        case .failed(.tools):
            return "It needs Apple's Command Line Tools to build itself. Open Terminal, run xcode-select --install, and try again when that's done."
        case .failed(.download):
            return "It couldn't download the new version from GitHub. Check your connection and try again."
        case .failed(.build):
            return "The new version didn't build on this Mac. The log says why."
        case .failed:
            return "It couldn't put the new version in place. The log says why."
        case .stuck(.download):
            return "The download stopped halfway. Check your connection and try again."
        case .stuck(let step):
            return "It got stuck while \(step.words), so it was called off. Try again, and look at the log if it happens twice."
        case .couldNotStart:
            return "It couldn't start. The log says why."
        }
    }
}
