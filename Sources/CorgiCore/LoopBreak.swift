import Foundation

/// Where a loop can be left without a jump: its 1/`parts` marks (the next footfall of a walk, the end of a bite), or
/// any moment it's showing its first picture, which is what the way out was drawn from.
public enum LoopBreak {
    /// Seconds from `elapsed` until the next such moment. A held or repeated pose counts wherever it comes back.
    /// Zero when it can leave right now, nil for an empty loop.
    public static func wait(elapsed: TimeInterval, reel: Reel, parts: Int) -> TimeInterval? {
        guard let first = reel.pictures.first, parts > 0, elapsed.isFinite else { return nil }
        let cycle = reel.duration, count = reel.pictures.count
        let into = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        // When each frame starts, and which one is showing.
        var starts: [TimeInterval] = [], t: TimeInterval = 0
        for time in reel.times {
            starts.append(t)
            t += time
        }
        let now = starts.lastIndex { $0 <= into } ?? 0
        if reel.pictures[now] == first { return 0 }
        let mark = (1...parts).map { cycle * Double($0) / Double(parts) }.first { $0 > into } ?? cycle
        let again = (now + 1..<count).first { reel.pictures[$0] == first }.map { starts[$0] } ?? cycle
        let left = min(mark, again) - into
        return left < 0.02 ? 0 : left
    }
}
