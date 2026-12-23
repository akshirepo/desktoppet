#if canImport(AppKit)
import CorgiCore
import XCTest
@testable import DesktopPet

final class UpdateRunTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("update-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// Runs `script` as the updater runs update.sh and gives back how it ended and the percentages it showed.
    private func run(_ script: String, patience: TimeInterval = 60) throws -> (problem: UpdateProblem?, percents: [Int], log: String) {
        let file = folder.appendingPathComponent("update.sh"), log = folder.appendingPathComponent("update.log")
        try script.write(to: file, atomically: true, encoding: .utf8)
        let run = UpdateRun(script: file, arguments: [], log: log, patience: patience)
        var percents: [Int] = [], problem: UpdateProblem?
        run.onProgress = { percents.append($0.percent) }
        let ended = expectation(description: "ended")
        run.start {
            problem = $0
            ended.fulfill()
        }
        wait(for: [ended], timeout: 20)
        return (problem, percents, try String(contentsOf: log, encoding: .utf8))
    }

    func testItCountsAlongAndFinishes() throws {
        let result = try run("""
        echo "@@ download"; printf 'Receiving objects:  50%% (1/2)\\r'; sleep 0.8
        echo "@@ build"; echo "[1/2] Compiling" >&2; sleep 0.8
        echo "@@ done"
        """)
        XCTAssertNil(result.problem)
        XCTAssertEqual(result.percents, [28, 75, 100])
        XCTAssertTrue(result.log.contains("Compiling"), "errors are in the log too")
    }

    func testItSaysWhereItWentWrong() throws {
        XCTAssertEqual(try run("echo '@@ build'; exit 1").problem, .failed(.build))
        XCTAssertEqual(try run("echo '@@ install'").problem, .failed(.install), "it ended before it was done")
    }

    /// The hang that showed "Updating…" for ever: something it started waits for an answer that never comes.
    func testAHangIsCalledOff() throws {
        let start = Date()
        let result = try run("echo '@@ download'; sleep 300; echo '@@ done'", patience: 1)
        XCTAssertEqual(result.problem, .stuck(.download))
        XCTAssertLessThan(Date().timeIntervalSince(start), 8)
    }
}
#endif
