import Foundation
import Testing
@testable import TicketPilotCore

/// Answers each call with `answer`, and records it.
final class AnsweringRunner: ProcessRunning, @unchecked Sendable {
    struct Call: Equatable { var executable: String; var arguments: [String] }
    private let lock = NSLock()
    private var stored: [Call] = []
    private let answer: @Sendable (String, [String]) -> ProcessResult
    var calls: [Call] { lock.withLock { stored } }

    init(_ answer: @escaping @Sendable (String, [String]) -> ProcessResult) {
        self.answer = answer
    }

    func run(_ executable: String, _ arguments: [String], currentDirectory: URL?) throws -> ProcessResult {
        lock.withLock { stored.append(Call(executable: executable, arguments: arguments)) }
        return answer(executable, arguments)
    }
}

private func ok(_ output: String = "") -> ProcessResult {
    ProcessResult(status: 0, output: output, error: "")
}

private func failed(_ error: String) -> ProcessResult {
    ProcessResult(status: 1, output: "", error: error)
}

@Suite(.timeLimit(.minutes(1))) struct TerminalControllersTests {
    static let processTable = """
      100 ttys001  login
      101 ttys001  -zsh
      140 ttys001  /Users/me/.local/bin/claude
      150 ttys001  git
      200 ttys002  -zsh
      230 ttys002  sleep
      300 ??       launchd
    """

    // MARK: - Folders from ttys

    @Test func test_ttyFoldersReadTheClaudeOfATTYElseItsNewestProcess() {
        let pids = TTYFolders.processes(onTTYs: ["ttys001", "ttys002"], inProcessTable: Self.processTable)
        #expect(pids == ["ttys001": 140, "ttys002": 230])
    }

    @Test func test_ttyFoldersMapTheTTYsToTheFoldersLsofReports() {
        let runner = AnsweringRunner { executable, _ in
            executable == "/bin/ps" ? ok(Self.processTable) : ok("p140\nfcwd\nn/r/wt\np230\nfcwd\nn/tmp\n")
        }
        let folders = TTYFolders.folders(ttys: ["/dev/ttys001", "/dev/ttys002", "/dev/ttys009"], runner: runner)
        #expect(folders == ["/dev/ttys001": "/r/wt", "/dev/ttys002": "/tmp"])
        let lsof = runner.calls.last
        #expect(lsof?.executable == "/usr/sbin/lsof")
        #expect(lsof.map { Set($0.arguments.last?.split(separator: ",").map(String.init) ?? []) } == ["140", "230"])
    }

    // MARK: - iTerm and Terminal

    @Test func test_iTermListsSessionsWithTheFolderOfTheirTTY() throws {
        let fields = "\u{1F}", end = "\u{1E}\n"
        let runner = AnsweringRunner { executable, _ in
            switch executable {
            case "/usr/bin/osascript": ok("S1\(fields)✳ ABC-1 (claude)\(fields)/dev/ttys001\(end)S2\(fields)~ (-zsh)\(fields)/dev/ttys002\(end)")
            case "/bin/ps": ok(Self.processTable)
            default: ok("p140\nn/r/wt\np230\nn/Users/me\n")
            }
        }
        #expect(try ITermController(runner: runner).listTerminals() == [
            TerminalSurface(id: "S1", name: "✳ ABC-1 (claude)", workingDirectory: "/r/wt"),
            TerminalSurface(id: "S2", name: "~ (-zsh)", workingDirectory: "/Users/me"),
        ])
    }

    @Test func test_terminalFocusesTheTabOfItsWindow() throws {
        let runner = AnsweringRunner { _, _ in ok() }
        try TerminalAppController(runner: runner).focus(terminalID: "12300/2")
        let script = try #require(runner.calls.first?.arguments.last)
        #expect(script.contains("set w to window id 12300"))
        #expect(script.contains("set selected tab of w to tab 2 of w"))
        #expect(throws: TerminalControlError.self) { try TerminalAppController(runner: runner).focus(terminalID: "x") }
    }

    @Test func test_listScriptsCannotTypeIntoNorCloseATab() {
        for script in [ITermController.listScript, TerminalAppController.listScript] {
            for word in ["write", "do script", "close", "keystroke"] {
                #expect(!script.contains(word), "\(word)")
            }
        }
    }

    @Test func test_appleScriptFailuresAreNamed() {
        let denied = AnsweringRunner { _, _ in failed("execution error: Not authorized to send Apple events to iTerm. (-1743)") }
        #expect(throws: TerminalControlError(app: "iTerm", reason: .permissionDenied)) {
            try ITermController(runner: denied).activate()
        }
        let unanswered = AnsweringRunner { _, _ in failed("Terminal got an error: AppleEvent timed out. (-1712)") }
        #expect(throws: TerminalControlError(app: "Terminal", reason: .timedOut)) {
            try TerminalAppController(runner: unanswered).activate()
        }
        let alert = TerminalControlError(app: "iTerm", reason: .permissionDenied).alertText
        #expect(alert.title == "TicketPilot cannot control iTerm")
        #expect(alert.message.contains("Automation"))
    }

    // MARK: - WezTerm

    static let wezTermPanes = """
    [{"window_id":3,"tab_id":0,"pane_id":7,"title":"~","cwd":"file://host/Users/me"},
     {"window_id":3,"tab_id":1,"pane_id":8,"title":"✳ ABC-1","cwd":"file:///private/tmp/a%20b"}]
    """

    @Test func test_wezTermListsPanesWithTheirFolder() throws {
        let runner = AnsweringRunner { _, _ in ok(Self.wezTermPanes) }
        #expect(try WezTermController(runner: runner, cli: "/w").listTerminals() == [
            TerminalSurface(id: "7", name: "~", workingDirectory: "/Users/me"),
            TerminalSurface(id: "8", name: "✳ ABC-1", workingDirectory: "/private/tmp/a b"),
        ])
    }

    @Test func test_wezTermOpensATabInItsWindowThenTypesTheCommand() throws {
        let runner = AnsweringRunner { _, arguments in
            arguments.dropFirst().first == "spawn" ? ok("9\n") : ok(Self.wezTermPanes)
        }
        try WezTermController(runner: runner, cli: "/w").openTab(directory: "/r", command: "cd '/r' && claude", title: "")
        #expect(runner.calls == [
            .init(executable: "/w", arguments: ["cli", "list", "--format", "json"]),
            .init(executable: "/w", arguments: ["cli", "spawn", "--window-id", "3", "--cwd", "/r"]),
            .init(executable: "/w", arguments: ["cli", "send-text", "--pane-id", "9", "--no-paste", "cd '/r' && claude\n"]),
            .init(executable: "/w", arguments: ["cli", "activate-pane", "--pane-id", "9"]),
            .init(executable: "/usr/bin/open", arguments: ["-a", "WezTerm"]),
        ])
    }

    @Test func test_wezTermIsLaunchedWhenItsCLICannotReachIt() throws {
        final class Counter: @unchecked Sendable { var lists = 0 }
        let counter = Counter()
        let runner = AnsweringRunner { executable, _ in
            guard executable == "/w" else { return ok() }
            counter.lists += 1
            return counter.lists < 3 ? failed("failed to connect to Socket") : ok("[]")
        }
        let controller = WezTermController(runner: runner, cli: "/w", retryDelay: 0)
        #expect(try controller.listTerminals() == [])
        #expect(runner.calls.map(\.executable) == ["/w", "/usr/bin/open", "/w", "/w"])
        let never = AnsweringRunner { executable, _ in executable == "/w" ? failed("no") : ok() }
        #expect(throws: TerminalControlError(app: "WezTerm", reason: .notRunning, message: "WezTerm did not start.")) {
            try WezTermController(runner: never, cli: "/w", retryDelay: 0).listTerminals()
        }
    }

    // MARK: - kitty

    @Test func test_kittyListsTheWindowsOfEveryTab() throws {
        let runner = AnsweringRunner { _, _ in
            ok(#"[{"id":1,"tabs":[{"id":1,"windows":[{"id":1,"title":"~","cwd":"/Users/me"}]},"# +
               #"{"id":2,"windows":[{"id":2,"title":"✳ ABC-1","cwd":"/r"}]}]}]"#)
        }
        #expect(try KittyController(runner: runner, kitten: "/k", socket: "unix:/tmp/kitty").listTerminals() == [
            TerminalSurface(id: "1", name: "~", workingDirectory: "/Users/me"),
            TerminalSurface(id: "2", name: "✳ ABC-1", workingDirectory: "/r"),
        ])
        #expect(runner.calls.first?.arguments == ["@", "--to", "unix:/tmp/kitty", "ls"])
    }

    @Test func test_kittyOpensATabThenTypesTheCommandEscaped() throws {
        let runner = AnsweringRunner { _, arguments in arguments.contains("launch") ? ok("5\n") : ok() }
        try KittyController(runner: runner, kitten: "/k", socket: "unix:/s")
            .openTab(directory: "/r", command: #"cd '/r' && echo a\b"#, title: "")
        #expect(runner.calls.map(\.arguments) == [
            ["@", "--to", "unix:/s", "launch", "--type=tab", "--cwd", "/r"],
            ["@", "--to", "unix:/s", "send-text", "--match", "id:5", #"cd '/r' && echo a\\b\r"#],
            ["@", "--to", "unix:/s", "focus-window", "--match", "id:5"],
            ["-a", "kitty"],
        ])
    }

    @Test func test_kittySocketIsTheNamedSocketOfARunningKitty() {
        #expect(KittyController.listeningPath(lsofOutput: "p16106\nn->0x7fa2\nn/tmp/kitty-16106\n") == "/tmp/kitty-16106")
        #expect(KittyController.listeningPath(lsofOutput: "p16106\nn->0x7fa2\n") == nil)
        let listening = AnsweringRunner { executable, _ in
            executable == "/usr/bin/pgrep" ? ok("16106\n") : ok("p16106\nn/tmp/kitty-16106\n")
        }
        #expect(KittyController.socket(runner: listening) == "unix:/tmp/kitty-16106")
        let notRunning = AnsweringRunner { _, _ in failed("") }
        #expect(KittyController.socket(runner: notRunning) == nil)
    }
}
