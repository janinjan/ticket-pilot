import Foundation

/// Drives WezTerm through `wezterm cli`, which talks to the running WezTerm. It lists and focuses panes,
/// and opens a new tab, typing the command into its fresh shell; it never types into an existing pane.
public struct WezTermController: ScriptableTerminal {
    public var runner: ProcessRunning
    public var cli: String
    /// Pause between two tries to reach a WezTerm that is starting.
    public var retryDelay: TimeInterval

    /// Tries to reach WezTerm once launched: about five seconds.
    public static let startAttempts = 10

    public init(runner: ProcessRunning, cli: String, retryDelay: TimeInterval = 0.5) {
        self.runner = runner
        self.cli = cli
        self.retryDelay = retryDelay
    }

    /// "<dir>/WezTerm.app/Contents/MacOS/wezterm" in the first directory where it exists.
    public static func cliPath(applicationDirectories: [URL] = TerminalDetector.defaultDirectories) -> String? {
        applicationDirectories
            .map { $0.appendingPathComponent("WezTerm.app/Contents/MacOS/wezterm").path }
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Starts WezTerm first when it is not running.
    public func listTerminals() throws -> [TerminalSurface] {
        try panes().map { pane in
            TerminalSurface(id: String(pane.paneID), name: pane.title, workingDirectory: pane.folder)
        }
    }

    public func focus(terminalID: String) throws {
        _ = try call(["cli", "activate-pane", "--pane-id", terminalID])
        try activate()
    }

    public func activate() throws {
        let result = try run("/usr/bin/open", ["-a", "WezTerm"])
        guard result.status == 0 else {
            throw TerminalControlError(app: "WezTerm", reason: .failed, message: result.error.trimmed)
        }
    }

    /// Opens a tab in the first window (a new window when none is open) in `directory`, then types
    /// `command` into its shell. WezTerm titles its tab after what runs in it: `title` is not used.
    public func openTab(directory: String, command: String, title: String) throws {
        let window = try panes().first?.windowID
        let placement = window.map { ["--window-id", String($0)] } ?? ["--new-window"]
        let pane = try call(["cli", "spawn"] + placement + ["--cwd", directory]).trimmed
        guard !pane.isEmpty else {
            throw TerminalControlError(app: "WezTerm", reason: .failed, message: "WezTerm opened no tab.")
        }
        _ = try call(["cli", "send-text", "--pane-id", pane, "--no-paste", command + "\n"])
        try focus(terminalID: pane)
    }

    struct Pane: Equatable {
        var paneID: Int
        var windowID: Int
        var title: String
        var folder: String
    }

    /// The panes of a running WezTerm, launching it first when its CLI cannot reach it.
    private func panes() throws -> [Pane] {
        if let output = try? call(["cli", "list", "--format", "json"]) {
            return try Self.parse(output)
        }
        try activate()
        for attempt in 1...Self.startAttempts {
            if let output = try? call(["cli", "list", "--format", "json"]) {
                return try Self.parse(output)
            }
            if attempt < Self.startAttempts { Thread.sleep(forTimeInterval: retryDelay) }
        }
        throw TerminalControlError(app: "WezTerm", reason: .notRunning, message: "WezTerm did not start.")
    }

    /// `wezterm cli list --format json` in; its `cwd` is a `file://host/path` URL.
    static func parse(_ output: String) throws -> [Pane] {
        guard let data = output.data(using: .utf8),
              let panes = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            throw TerminalControlError(app: "WezTerm", reason: .failed, message: "WezTerm returned no pane list.")
        }
        return panes.compactMap { pane in
            guard let paneID = pane["pane_id"] as? Int, let windowID = pane["window_id"] as? Int else { return nil }
            let cwd = pane["cwd"] as? String ?? ""
            let folder = URL(string: cwd).map(\.path) ?? ""
            return Pane(paneID: paneID, windowID: windowID, title: pane["title"] as? String ?? "", folder: folder)
        }
    }

    private func call(_ arguments: [String]) throws -> String {
        let result = try run(cli, arguments)
        guard result.status == 0 else {
            throw TerminalControlError(app: "WezTerm", reason: .failed, message: result.error.trimmed)
        }
        return result.output
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> ProcessResult {
        do {
            return try runner.run(executable, arguments, currentDirectory: nil)
        } catch {
            throw TerminalControlError(app: "WezTerm", reason: .failed, message: "\(error)")
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
