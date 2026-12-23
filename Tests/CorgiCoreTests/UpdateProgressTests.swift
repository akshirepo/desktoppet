@testable import CorgiCore
import XCTest

final class UpdateProgressTests: XCTestCase {
    /// What an update really prints, from the first line to the last.
    func testItFollowsAWholeUpdate() {
        var p = UpdateProgress()
        var seen: [Int] = []
        for line in """
        == Tue Dec 22 20:10:02 PST 2026 updating /Applications/DesktopPet.app
        @@ tools
        /Library/Developer/CommandLineTools
        @@ download
        remote: Counting objects:  39% (1880/4818)
        Receiving objects:   0% (1/4818)
        Receiving objects:  50% (2409/4818), 45.11 MiB | 9.10 MiB/s
        Receiving objects: 100% (4818/4818), 107.60 MiB | 9.10 MiB/s, done.
        Resolving deltas: 100% (19/19), done.
        got 7f8f693a8c314af70f9cde9a50e8ae1b605551e1
        @@ build
        Building for production...
        [0/4] Write sources
        [2 / 4] Compiling CorgiCore Brain.swift
        [4/4] Linking DesktopPet
        Build complete! (26.34 sec)
        @@ install
        @@ done
        """.split(separator: "\n") where p.read(String(line)) { seen.append(p.percent) }
        XCTAssertEqual(seen, [1, 28, 55, 55, 75, 95, 95, 100])
        XCTAssertEqual(p.step, .done)
    }

    func testItNeverGoesBack() {
        var p = UpdateProgress()
        p.read("@@ download")
        p.read("Receiving objects:  80% (3854/4818)")
        let far = p.fraction
        XCTAssertFalse(p.read("Receiving objects:   2% (97/4818)"), "a second try after the first one broke off")
        XCTAssertEqual(p.fraction, far)
    }

    func testOtherLinesMeanNothing() {
        var p = UpdateProgress()
        p.read("@@ build")
        for line in ["", "[", "[]", "[x/y]", "[3/0]", "@@", "@@ party", "Receiving objects:  50% (1/2)", "warning: [1/2] of it"] {
            XCTAssertFalse(p.read(line), line)
        }
        XCTAssertEqual(p.step, .build)
    }

    func testEveryProblemSaysWhatToDo() {
        for step in UpdateProgress.Step.allCases {
            for problem in [UpdateProblem.failed(step), .stuck(step)] {
                XCTAssertTrue(problem.words.hasSuffix("."), "\(problem)")
                XCTAssertTrue(problem.words.contains("try again") || problem.words.contains("Try again") || problem.words.contains("log"), "\(problem)")
            }
        }
    }
}
