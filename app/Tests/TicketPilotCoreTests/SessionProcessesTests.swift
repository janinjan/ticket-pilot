import Foundation
import Testing
@testable import TicketPilotCore

@Suite(.timeLimit(.minutes(1))) struct SessionProcessesTests {
    /// `ps` and `lsof` as the system answers them.
    final class Runner: ProcessRunning, @unchecked Sendable {
        let processes: String
        let folders: [Int32: String]
        init(processes: String, folders: [Int32: String]) {
            self.processes = processes
            self.folders = folders
        }

        func run(_ executable: String, _ arguments: [String], currentDirectory: URL?) throws -> ProcessResult {
            if executable == SessionProcesses.ps { return ProcessResult(status: 0, output: processes, error: "") }
            guard let pid = Int32(arguments[2]), let folder = folders[pid] else {
                return ProcessResult(status: 1, output: "", error: "")
            }
            return ProcessResult(status: 0, output: "p\(pid)\nfcwd\nn\(folder)\n", error: "")
        }
    }

    static func run(sessionID: String? = "a1b2-c3", repoPath: String = "/repos/ios") -> Run {
        Run(
            id: "ABC-1--ios", key: "ABC-1", repo: "ios", repoPath: repoPath, worktree: "/repos/ios-wt/abc-1",
            branch: "abc-1", sessionID: sessionID, session: nil, step: 3, stepName: "research", status: .waiting,
            waiting: nil, history: [], updatedAt: Date()
        )
    }

    static let processes = """
      101 claude /ticket-pilot:start ABC-1
      102 /Users/me/.local/bin/claude --resume a1b2-c3
      103 claude /ticket-pilot:start ABC-12
      104 claude --dangerously-skip-permissions
      105 vim /ticket-pilot:start ABC-1
      106 claude /ticket-pilot:start ABC-1
      107 claude -r a1b2-c3
    """

    @Test func test_findsTheSessionOfTheRunOnly() {
        let runner = Runner(processes: Self.processes, folders: [101: "/repos/ios", 106: "/repos/android"])
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("tp-\(UUID().uuidString)")
        // 101 starts the ticket from its repo; 102 and 107 resume its session; 106 runs the same ticket in
        // another repo; 103 is another ticket, 104 another session, 105 not Claude Code.
        #expect(SessionProcesses.find(for: Self.run(), runner: runner, projectsDirectory: empty) == [101, 102, 107])
    }

    @Test func test_aRunWithoutSessionIDIsFoundByItsTicketAndFolder() {
        let runner = Runner(processes: Self.processes, folders: [101: "/repos/ios", 106: "/repos/android"])
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("tp-\(UUID().uuidString)")
        #expect(SessionProcesses.find(for: Self.run(sessionID: nil), runner: runner, projectsDirectory: empty) == [101])
    }

    @Test func test_nothingWhenThePsListFails() {
        struct Failing: ProcessRunning {
            func run(_ executable: String, _ arguments: [String], currentDirectory: URL?) throws -> ProcessResult {
                ProcessResult(status: 1, output: "", error: "denied")
            }
        }
        #expect(SessionProcesses.find(for: Self.run(), runner: Failing()).isEmpty)
    }

    @Test func test_endAsksThenForcesWhatIsLeft() {
        var sent: [(Int32, Int32)] = []
        // 1 quits on SIGTERM; 2 stays.
        var alive: Set<Int32> = [1, 2]
        SessionProcesses.end([1, 2], grace: 0.2) { pid, signal in
            sent.append((pid, signal))
            if signal == SIGTERM, pid == 1 { alive.remove(1) }
            if signal == SIGKILL { alive.remove(pid) }
            return signal == 0 ? (alive.contains(pid) ? 0 : -1) : 0
        }
        #expect(sent.filter { $0.1 == SIGTERM }.map(\.0) == [1, 2])
        #expect(sent.filter { $0.1 == SIGKILL }.map(\.0) == [2])
        #expect(alive.isEmpty)
    }

    @Test func test_theConfirmationNamesTheOpenSession() {
        let runs = URL(fileURLWithPath: "/state/runs")
        let plan = ReleasePlan.make(run: Self.run(), runsDirectory: runs, abandoning: true, sessionProcesses: [101])
        #expect(plan.lines.first == "Claude Code session, still open: it is closed")
        #expect(plan.sessionProcesses == [101])
        let closed = ReleasePlan.make(run: Self.run(), runsDirectory: runs, abandoning: true)
        #expect(!closed.lines.contains { $0.hasPrefix("Claude Code session") })
    }
}
