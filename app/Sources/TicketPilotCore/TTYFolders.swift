import Foundation

/// The folder each terminal tab works in, from its tty, for terminals that do not report it (iTerm, without
/// shell integration, and Terminal): the folder of the `claude` running on the tty, else of its newest process.
enum TTYFolders {
    /// "/dev/ttys006" → folder. A tty whose processes cannot be read is left out.
    static func folders(ttys: [String], runner: ProcessRunning) -> [String: String] {
        let names = Set(ttys.map(shortName))
        guard !names.isEmpty,
              let table = try? runner.run("/bin/ps", ["-axo", "pid=,tty=,comm="], currentDirectory: nil),
              table.status == 0
        else { return [:] }
        let pids = processes(onTTYs: names, inProcessTable: table.output)
        guard !pids.isEmpty,
              let listing = try? runner.run(
                  "/usr/sbin/lsof", ["-a", "-b", "-n", "-P", "-d", "cwd", "-Fpn", "-p", pids.values.map(String.init).joined(separator: ",")],
                  currentDirectory: nil
              )
        else { return [:] }
        let folderByPID = workingDirectories(lsofOutput: listing.output)
        var folders: [String: String] = [:]
        for tty in ttys {
            if let pid = pids[shortName(tty)], let folder = folderByPID[pid] {
                folders[tty] = folder
            }
        }
        return folders
    }

    /// The process to read the folder of, per tty: its `claude`, else its newest process.
    static func processes(onTTYs names: Set<String>, inProcessTable table: String) -> [String: Int] {
        var chosen: [String: (pid: Int, isClaude: Bool)] = [:]
        for line in table.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard fields.count == 3, let pid = Int(fields[0]) else { continue }
            let tty = String(fields[1])
            guard names.contains(tty) else { continue }
            let command = fields[2].trimmingCharacters(in: .whitespaces)
            let isClaude = command == "claude" || command.hasSuffix("/claude")
            if let current = chosen[tty], current.isClaude && !isClaude || current.isClaude == isClaude && current.pid > pid {
                continue
            }
            chosen[tty] = (pid, isClaude)
        }
        return chosen.mapValues(\.pid)
    }

    /// `lsof -Fpn` output in ("p<pid>", then "n<path>"), pid → folder out.
    static func workingDirectories(lsofOutput: String) -> [Int: String] {
        var folders: [Int: String] = [:]
        var pid: Int?
        for line in lsofOutput.split(separator: "\n") {
            if line.hasPrefix("p") {
                pid = Int(line.dropFirst())
            } else if line.hasPrefix("n"), let current = pid {
                folders[current] = String(line.dropFirst())
            }
        }
        return folders
    }

    private static func shortName(_ tty: String) -> String {
        tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty
    }
}
