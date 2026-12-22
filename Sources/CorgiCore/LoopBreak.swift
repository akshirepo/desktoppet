import Foundation

/// Where a loop can be left without a jump: its 1/`parts` marks (the next footfall of a walk, the end of a bite), or
/// any moment it's showing its first picture, which is what the way out was drawn from.
public enum LoopBreak {
    /// Seconds from `elapsed` until the next such moment. `pictures` is which picture each frame shows, so a held or
    /// repeated pose counts wherever it comes back. Zero when it can leave right now, nil for an empty loop.
    public static func wait(elapsed: TimeInterval, pictures: [Int], frameDuration: TimeInterval, parts: Int) -> TimeInterval? {
        guard let first = pictures.first, frameDuration > 0, parts > 0, elapsed.isFinite else { return nil }
        let cycle = Double(pictures.count) * frameDuration
        let into = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        let now = min(Int(into / frameDuration), pictures.count - 1)
        if pictures[now] == first { return 0 }
        let part = cycle / Double(parts)
        let mark = part - into.truncatingRemainder(dividingBy: part)
        let again = (now + 1..<pictures.count).first { pictures[$0] == first } ?? pictures.count
        let left = min(mark, Double(again) * frameDuration - into)
        return left < 0.02 ? 0 : left
    }
}
