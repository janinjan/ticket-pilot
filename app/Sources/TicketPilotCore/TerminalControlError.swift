import Foundation

/// A failure to drive iTerm, Terminal, WezTerm or kitty. Each of them falls back to the `.command` launcher,
/// which opens a new tab or window rather than finding the session's own.
public struct TerminalControlError: ScriptableTerminalError, Equatable {
    public enum Reason: String, Sendable {
        /// Automation permission for the app was refused (error -1743).
        case permissionDenied
        /// The script did not finish: most likely the Automation prompt was left unanswered.
        case timedOut
        /// The app's command-line tool was not found in its bundle.
        case notInstalled
        /// The app did not start, or never answered its command-line tool.
        case notRunning
        case failed
    }

    public var app: String
    public var reason: Reason
    public var message: String

    public init(app: String, reason: Reason, message: String = "") {
        self.app = app
        self.reason = reason
        self.message = message
    }

    public var kind: String { reason.rawValue }

    public var alertText: AlertText {
        let fallback = "Until then, sessions open in a new tab, without finding the one already open."
        switch reason {
        case .permissionDenied:
            return AlertText(
                title: "TicketPilot cannot control \(app)",
                message: "Allow TicketPilot to control \(app) in System Settings › Privacy & Security › "
                    + "Automation. \(fallback)"
            )
        case .timedOut:
            return AlertText(
                title: "\(app) did not answer",
                message: "macOS may be waiting for your answer to the Automation prompt. Allow TicketPilot to "
                    + "control \(app) in System Settings › Privacy & Security › Automation. \(fallback)"
            )
        case .notInstalled, .notRunning, .failed:
            let detail = message.isEmpty ? "" : "\(message)\n\n"
            return AlertText(title: "\(app) did not answer", message: detail + fallback)
        }
    }
}

/// Runs AppleScript through `/usr/bin/osascript` for one app, its failures as `TerminalControlError`.
struct AppleScriptRunner: Sendable {
    var app: String
    var runner: ProcessRunning

    static let fieldSeparator = "\u{1F}"
    static let recordSeparator = "\u{1E}"

    func execute(_ script: String) throws -> String {
        let result: ProcessResult
        do {
            result = try runner.run("/usr/bin/osascript", ["-e", script], currentDirectory: nil)
        } catch {
            throw TerminalControlError(app: app, reason: .failed, message: "\(error)")
        }
        guard result.status == 0 else {
            if result.error.contains("-1743") { throw TerminalControlError(app: app, reason: .permissionDenied) }
            if result.error.contains("timed out after") || result.error.contains("-1712") {
                throw TerminalControlError(app: app, reason: .timedOut)
            }
            let message = result.error.trimmingCharacters(in: .whitespacesAndNewlines)
            throw TerminalControlError(app: app, reason: .failed, message: message)
        }
        return result.output
    }

    /// Records of `fieldCount` fields, as the list scripts write them (ASCII 31 between fields, 30 after each).
    static func records(_ output: String, fieldCount: Int) -> [[String]] {
        output.components(separatedBy: recordSeparator).compactMap { record in
            let fields = record.trimmingCharacters(in: .newlines).components(separatedBy: fieldSeparator)
            guard fields.count == fieldCount, !fields[0].isEmpty else { return nil }
            return fields
        }
    }
}
