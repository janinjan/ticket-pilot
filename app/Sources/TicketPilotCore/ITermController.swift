import Foundation

/// Drives iTerm through its AppleScript dictionary. It lists and focuses sessions, and opens a new tab,
/// typing the command into its fresh shell; it never types into an existing session.
public struct ITermController: ScriptableTerminal {
    public var runner: ProcessRunning

    public init(runner: ProcessRunning) {
        self.runner = runner
    }

    private var script: AppleScriptRunner { AppleScriptRunner(app: "iTerm", runner: runner) }

    /// A session's name is its title, followed by its job ("✳ ABC-1 … (claude)"). Its folder is read from
    /// its tty: iTerm only knows it with shell integration.
    public func listTerminals() throws -> [TerminalSurface] {
        let records = AppleScriptRunner.records(try script.execute(Self.listScript), fieldCount: 3)
        let folders = TTYFolders.folders(ttys: records.map { $0[2] }, runner: runner)
        return records.map { TerminalSurface(id: $0[0], name: $0[1], workingDirectory: folders[$0[2]] ?? "") }
    }

    public func focus(terminalID: String) throws {
        _ = try script.execute("""
        tell application "iTerm"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if unique id of s is \(GhosttyController.literal(terminalID)) then
                            select w
                            select t
                            select s
                            activate
                            return
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        """)
    }

    public func activate() throws {
        _ = try script.execute("""
        tell application "iTerm" to activate
        """)
    }

    /// Opens a tab in the current window (a new window when none is open) and types `command`, which
    /// changes to `directory` itself. The session takes the title Claude Code gives it: `title` is not used.
    public func openTab(directory: String, command: String, title: String) throws {
        _ = try script.execute("""
        tell application "iTerm"
            activate
            if (count of windows) is 0 then
                set w to (create window with default profile)
            else
                set w to current window
                tell w to create tab with default profile
            end if
            tell current session of w to write text \(GhosttyController.literal(command))
        end tell
        """)
    }

    /// The AppleScript sources, exposed so tests can check that none can type into or close a session.
    static let listScript = """
        tell application "iTerm"
            set output to ""
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        set output to output & (unique id of s) & (ASCII character 31) & (name of s) \
        & (ASCII character 31) & (tty of s) & (ASCII character 30) & linefeed
                    end repeat
                end repeat
            end repeat
            return output
        end tell
        """
}
