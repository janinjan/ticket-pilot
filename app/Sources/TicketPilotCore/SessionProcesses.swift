import Foundation

/// The Claude Code processes of a run's session, found in the process list, so that removing the run ends
/// them too: a session left open could start the run again. A process is the run's when it is `claude`
/// resuming the run's session id, or `claude` started on `/ticket-pilot:start <KEY>` from one of the run's
/// folders (another repo may run the same ticket).
public enum SessionProcesses {
    static let ps = "/bin/ps"
    static let lsof = "/usr/sbin/lsof"

    public static func find(
        for run: Run, runner: ProcessRunning, projectsDirectory: URL = SessionCommand.defaultProjectsDirectory()
    ) -> [Int32] {
        guard let list = try? runner.run(ps, ["-axo", "pid=,args="], currentDirectory: nil), list.status == 0
        else { return [] }
        let folders = Set(SessionLocator.candidateFolders(for: run, projectsDirectory: projectsDirectory).map(standardized))
        return candidates(psOutput: list.output, run: run).compactMap { candidate in
            if candidate.bySessionID { return candidate.pid }
            guard let cwd = workingDirectory(of: candidate.pid, runner: runner) else { return nil }
            return folders.contains(standardized(cwd)) ? candidate.pid : nil
        }
    }

    /// The `claude` processes of `psOutput` (`ps -axo pid=,args=`) that resume the run's session, or that
    /// start its ticket (`bySessionID` false: their folder is still to check).
    static func candidates(psOutput: String, run: Run) -> [(pid: Int32, bySessionID: Bool)] {
        psOutput.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 2, let pid = Int32(fields[0]), pid > 0,
                  (fields[1] as NSString).lastPathComponent == "claude"
            else { return nil }
            let arguments = Array(fields.dropFirst(2))
            if let sessionID = run.sessionID, !sessionID.isEmpty, resumes(arguments, sessionID: sessionID) {
                return (pid, true)
            }
            if starts(arguments, key: run.key) { return (pid, false) }
            return nil
        }
    }

    private static func resumes(_ arguments: [String], sessionID: String) -> Bool {
        for (index, argument) in arguments.enumerated() {
            if argument == "--resume=\(sessionID)" { return true }
            if ["--resume", "-r"].contains(argument), index + 1 < arguments.count, arguments[index + 1] == sessionID {
                return true
            }
        }
        return false
    }

    private static func starts(_ arguments: [String], key: String) -> Bool {
        for (index, argument) in arguments.enumerated() where argument == "/ticket-pilot:start" {
            if index + 1 < arguments.count, arguments[index + 1] == key { return true }
        }
        return false
    }

    /// The folder `pid` runs in, from `lsof`.
    static func workingDirectory(of pid: Int32, runner: ProcessRunning) -> String? {
        guard let result = try? runner.run(lsof, ["-a", "-p", String(pid), "-d", "cwd", "-Fn"], currentDirectory: nil),
              result.status == 0
        else { return nil }
        return result.output.split(whereSeparator: \.isNewline)
            .first { $0.hasPrefix("n") }
            .map { String($0.dropFirst()) }
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Ends `pids`: asks first (SIGTERM), then forces the ones still there after `grace`.
    public static func end(
        _ pids: [Int32], grace: TimeInterval = 3,
        signal send: (Int32, Int32) -> Int32 = { Darwin.kill($0, $1) }
    ) {
        guard !pids.isEmpty else { return }
        for pid in pids { _ = send(pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(grace)
        var left = pids
        while !left.isEmpty, Date() < deadline {
            left = left.filter { send($0, 0) == 0 }
            if !left.isEmpty { Thread.sleep(forTimeInterval: 0.1) }
        }
        for pid in left { _ = send(pid, SIGKILL) }
    }
}
