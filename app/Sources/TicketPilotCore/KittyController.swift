import Foundation

/// Drives kitty through `kitten @`, over the socket kitty listens on when its remote control is on
/// (`allow_remote_control` and `listen_on` in kitty.conf). It lists and focuses windows, and opens a new
/// tab, typing the command into its fresh shell; it never types into an existing window.
public struct KittyController: ScriptableTerminal {
    public var runner: ProcessRunning
    public var kitten: String
    /// "unix:/path" of the running kitty's socket (`socket(runner:)`).
    public var socket: String

    public init(runner: ProcessRunning, kitten: String, socket: String) {
        self.runner = runner
        self.kitten = kitten
        self.socket = socket
    }

    /// "<dir>/kitty.app/Contents/MacOS/kitten" in the first directory where it exists.
    public static func kittenPath(applicationDirectories: [URL] = TerminalDetector.defaultDirectories) -> String? {
        applicationDirectories
            .map { $0.appendingPathComponent("kitty.app/Contents/MacOS/kitten").path }
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    /// The socket a running kitty listens on for remote control; nil when kitty is not running or does not
    /// listen (its remote control is off by default): then it is not driven, only opened with a script.
    public static func socket(runner: ProcessRunning) -> String? {
        guard let pids = try? runner.run("/usr/bin/pgrep", ["-x", "kitty"], currentDirectory: nil),
              pids.status == 0
        else { return nil }
        for pid in pids.output.split(separator: "\n") {
            let arguments = ["-a", "-b", "-n", "-P", "-U", "-Fn", "-p", String(pid)]
            guard let sockets = try? runner.run("/usr/sbin/lsof", arguments, currentDirectory: nil),
                  let path = listeningPath(lsofOutput: sockets.output)
            else { continue }
            return "unix:" + path
        }
        return nil
    }

    /// The first named socket in `lsof -U -Fn` output ("n/tmp/kitty-123"); kitty's other sockets are unnamed.
    static func listeningPath(lsofOutput: String) -> String? {
        lsofOutput.split(separator: "\n").first { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }
    }

    /// A window (kitty's name for a tab's pane) is listed with the title its program set and its folder.
    public func listTerminals() throws -> [TerminalSurface] {
        try Self.parse(call(["ls"]))
    }

    public func focus(terminalID: String) throws {
        _ = try call(["focus-window", "--match", "id:\(terminalID)"])
        try activate()
    }

    public func activate() throws {
        let result = try run("/usr/bin/open", ["-a", "kitty"])
        guard result.status == 0 else {
            throw TerminalControlError(app: "kitty", reason: .failed, message: result.error.trimmed)
        }
    }

    /// Opens a tab in `directory` and types `command` into its shell. kitty titles its tab after what runs
    /// in it: `title` is not used.
    public func openTab(directory: String, command: String, title: String) throws {
        let window = try call(["launch", "--type=tab", "--cwd", directory]).trimmed
        guard !window.isEmpty else {
            throw TerminalControlError(app: "kitty", reason: .failed, message: "kitty opened no tab.")
        }
        _ = try call(["send-text", "--match", "id:\(window)", Self.typed(command)])
        try focus(terminalID: window)
    }

    /// `send-text` reads Python escapes: backslashes are doubled, and a return ends the line.
    static func typed(_ command: String) -> String {
        command.replacingOccurrences(of: "\\", with: "\\\\") + "\\r"
    }

    /// `kitten @ ls` in: OS windows, their tabs, their windows.
    static func parse(_ output: String) throws -> [TerminalSurface] {
        guard let data = output.data(using: .utf8),
              let osWindows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            throw TerminalControlError(app: "kitty", reason: .failed, message: "kitty returned no window list.")
        }
        return osWindows.flatMap { osWindow in
            (osWindow["tabs"] as? [[String: Any]] ?? []).flatMap { tab in
                (tab["windows"] as? [[String: Any]] ?? []).compactMap { window in
                    guard let id = window["id"] as? Int else { return nil }
                    return TerminalSurface(
                        id: String(id), name: window["title"] as? String ?? "",
                        workingDirectory: window["cwd"] as? String ?? ""
                    )
                }
            }
        }
    }

    private func call(_ arguments: [String]) throws -> String {
        let result = try run(kitten, ["@", "--to", socket] + arguments)
        guard result.status == 0 else {
            throw TerminalControlError(app: "kitty", reason: .failed, message: result.error.trimmed)
        }
        return result.output
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> ProcessResult {
        do {
            return try runner.run(executable, arguments, currentDirectory: nil)
        } catch {
            throw TerminalControlError(app: "kitty", reason: .failed, message: "\(error)")
        }
    }
}
