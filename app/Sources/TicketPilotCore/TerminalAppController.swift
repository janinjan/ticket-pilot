import Foundation

/// Drives Terminal through its AppleScript dictionary. It lists and focuses tabs, and opens a new window
/// running the command (Terminal's scripting cannot open a tab); it never types into an existing tab.
public struct TerminalAppController: ScriptableTerminal {
    public var runner: ProcessRunning

    public init(runner: ProcessRunning) {
        self.runner = runner
    }

    private var script: AppleScriptRunner { AppleScriptRunner(app: "Terminal", runner: runner) }

    /// A tab is "<window id>/<tab index>"; its title is the one the program running in it set (Claude
    /// Code's), its folder is read from its tty.
    public func listTerminals() throws -> [TerminalSurface] {
        let records = AppleScriptRunner.records(try script.execute(Self.listScript), fieldCount: 3)
        let folders = TTYFolders.folders(ttys: records.map { $0[2] }, runner: runner)
        return records.map { TerminalSurface(id: $0[0], name: $0[1], workingDirectory: folders[$0[2]] ?? "") }
    }

    public func focus(terminalID: String) throws {
        let parts = terminalID.split(separator: "/")
        guard parts.count == 2, let window = Int(parts[0]), let tab = Int(parts[1]) else {
            throw TerminalControlError(app: "Terminal", reason: .failed, message: "Unknown tab \(terminalID).")
        }
        _ = try script.execute("""
        tell application "Terminal"
            set w to window id \(window)
            set selected tab of w to tab \(tab) of w
            set index of w to 1
            activate
        end tell
        """)
    }

    public func activate() throws {
        _ = try script.execute("""
        tell application "Terminal" to activate
        """)
    }

    /// Opens a new window running `command`, which changes to `directory` itself. The tab takes the title
    /// Claude Code gives it: `title` is not used.
    public func openTab(directory: String, command: String, title: String) throws {
        _ = try script.execute("""
        tell application "Terminal"
            activate
            do script \(GhosttyController.literal(command))
        end tell
        """)
    }

    /// The AppleScript sources, exposed so tests can check that none can type into or close a tab.
    static let listScript = """
        tell application "Terminal"
            set output to ""
            repeat with w in windows
                -- The Settings window has no tabs.
                try
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        set output to output & (id of w) & "/" & i & (ASCII character 31) & (custom title of t) \
        & (ASCII character 31) & (tty of t) & (ASCII character 30) & linefeed
                    end repeat
                end try
            end repeat
            return output
        end tell
        """
}
