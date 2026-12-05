import Foundation

public struct HealthCheck: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case claudeCLI, plugin, jiraSignIn, jiraReachable, mcp, repoPaths, diskSpace

        public var title: String {
            switch self {
            case .claudeCLI: "Claude Code"
            case .plugin: "Plugin"
            case .jiraSignIn: "Jira sign-in"
            case .jiraReachable: "Jira"
            case .mcp: "MCP servers"
            case .repoPaths: "Repos"
            case .diskSpace: "Disk space"
            }
        }
    }

    public var id: Kind
    public var ok: Bool
    public var detail: String
    public var fix: String?
    public var blocksStart: Bool
    public var blockedRepos: [String]
    /// True when only a new Atlassian sign-in can fix this check (missing, or refused by Jira); false when
    /// the Keychain itself refused access.
    public var needsSignIn: Bool
    /// For the Atlassian sign-in: Atlassian refused with its own explanation (`detail`), which a new
    /// sign-in would not change (an administrator block, for example).
    public var refusedByServer: Bool
    /// For the plugin check: the installed plugin compared with the copy the app carries.
    public var pluginState: PluginState?

    public init(
        id: Kind,
        ok: Bool,
        detail: String,
        fix: String? = nil,
        blocksStart: Bool = false,
        blockedRepos: [String] = [],
        needsSignIn: Bool = false,
        refusedByServer: Bool = false,
        pluginState: PluginState? = nil
    ) {
        self.id = id
        self.ok = ok
        self.detail = detail
        self.fix = fix
        self.blocksStart = blocksStart
        self.blockedRepos = blockedRepos
        self.needsSignIn = needsSignIn
        self.refusedByServer = refusedByServer
        self.pluginState = pluginState
    }
}

extension Array where Element == HealthCheck {
    /// The `claude` executable the doctor found, if any.
    public var claudePath: String? {
        first { $0.id == .claudeCLI && $0.ok }?.detail
    }

    /// A repo can start a run when no check blocks every start and none blocks that repo.
    public func canStart(repo: String) -> Bool {
        startBlocker(repo: repo) == nil
    }

    /// The first failed check that prevents starting a run on `repo`.
    public func startBlocker(repo: String) -> HealthCheck? {
        first { !$0.ok && ($0.blocksStart || $0.blockedRepos.contains(repo)) }
    }

    /// The first failed check that prevents starting a ticket by `route`: for a choice window,
    /// only a check that blocks every repo, since the window lets the user pick another one.
    public func startBlocker(for route: StartRoute) -> HealthCheck? {
        switch route {
        case let .direct(repo): startBlocker(repo: repo.name)
        case .pick: first { !$0.ok && $0.blocksStart }
        }
    }
}

/// Checks that everything a run needs is in place. Never logs or returns the Atlassian sign-in.
/// `signInLookup` reads the stored sign-in (`KeychainError.notFound` when there is none).
public struct Doctor: Sendable {
    private static let pluginKey = "ticket-pilot@ticket-pilot"
    private static let lowDiskBytes: Int64 = 10 * 1024 * 1024 * 1024
    /// The MCP servers step 1 reads with, by the word their name holds: Atlassian for the ticket and its
    /// pages, a design tool for the designs. A developer may have any design tool, or none.
    static let ticketTool = (name: "Atlassian", word: "atlassian")
    static let designTools = [
        (name: "Figma", word: "figma"), (name: "Miro", word: "miro"),
        (name: "Penpot", word: "penpot"), (name: "Sketch", word: "sketch"),
    ]

    /// Nil while there is no usable config: only the checks that need none run.
    private let config: AppConfig?
    private let home: URL
    private let runner: ProcessRunning
    /// `claude mcp list` asks every configured server in turn: with many, it outlasts the other checks.
    private let mcpRunner: ProcessRunning
    private let jira: JiraSearching?
    private let signInLookup: @Sendable () throws -> String
    private let freeBytes: @Sendable () -> Int64?
    private let claudeSearchPaths: [String]
    private let bundledPluginManifest: URL?

    /// An app started from the Finder has no shell `PATH`, so `claude` is looked up at its usual locations.
    public static func defaultClaudeSearchPaths(home: URL) -> [String] {
        [
            home.appendingPathComponent(".local/bin/claude").path,
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
    }

    public init(
        config: AppConfig?,
        home: URL,
        runner: ProcessRunning,
        jira: JiraSearching?,
        signInLookup: @escaping @Sendable () throws -> String,
        freeBytes: @escaping @Sendable () -> Int64?,
        claudeSearchPaths: [String]? = nil,
        bundledPluginManifest: URL? = nil,
        mcpRunner: ProcessRunning? = nil
    ) {
        self.config = config
        self.home = home
        self.runner = runner
        self.mcpRunner = mcpRunner ?? runner
        self.jira = jira
        self.signInLookup = signInLookup
        self.freeBytes = freeBytes
        self.claudeSearchPaths = claudeSearchPaths ?? Self.defaultClaudeSearchPaths(home: home)
        self.bundledPluginManifest = bundledPluginManifest
    }

    /// The manifest of the plugin copy inside the app bundle (`Resources/plugin`).
    public static func bundledPluginManifest(resources: URL?) -> URL? {
        resources?.appendingPathComponent("plugin/.claude-plugin/plugin.json")
    }

    public func run() async -> [HealthCheck] {
        Self.replacingMCP(in: await runWithoutMCP(), with: mcpServers())
    }

    /// Every check but the MCP servers', which stands as `checking`: `claude mcp list` asks every server in
    /// turn and can take half a minute, so the rest (the Jira sign-in first) is shown without waiting for it.
    public func runWithoutMCP() async -> [HealthCheck] {
        let claudePath = self.claudePath
        guard let config else {
            return [checkClaude(path: claudePath), checkPlugin(), Self.mcpChecking, checkDiskSpace()]
        }
        let jiraChecks = await checkJira(config)
        return [
            checkClaude(path: claudePath),
            checkPlugin(),
            jiraChecks.signIn,
            jiraChecks.reachable,
            Self.mcpChecking,
            checkRepoPaths(config),
            checkDiskSpace(),
        ]
    }

    /// The MCP servers' check, the slow one.
    public func mcpServers() -> HealthCheck {
        checkMCP(claudePath: claudePath)
    }

    /// The MCP check while `claude mcp list` runs: not a warning.
    public static let mcpChecking = HealthCheck(id: .mcp, ok: true, detail: "checking…")

    /// `checks` with their MCP check replaced by `mcp`; unchanged without `mcp`.
    public static func replacingMCP(in checks: [HealthCheck], with mcp: HealthCheck?) -> [HealthCheck] {
        guard let mcp else { return checks }
        return checks.map { $0.id == .mcp ? mcp : $0 }
    }

    private var claudePath: String? {
        claudeSearchPaths.first {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory)
                && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    // MARK: - Checks

    private func checkClaude(path: String?) -> HealthCheck {
        if let path {
            return HealthCheck(id: .claudeCLI, ok: true, detail: path)
        }
        return HealthCheck(
            id: .claudeCLI,
            ok: false,
            detail: "Claude Code not found",
            fix: "Install Claude Code: https://docs.claude.com/claude-code",
            blocksStart: true
        )
    }

    private func checkPlugin() -> HealthCheck {
        let installed = installedPluginVersion()
        let bundled = bundledPluginVersion()
        let state = PluginState.compare(installed: installed, bundled: bundled)
        let detail = "\(installed.map { "installed \($0)" } ?? "not installed") · bundled \(bundled ?? "none")"
        switch state {
        case .missing:
            return HealthCheck(
                id: .plugin,
                ok: false,
                detail: detail,
                fix: "claude plugin install \(Self.pluginKey)",
                blocksStart: true,
                pluginState: state
            )
        case .outdated:
            // The installed plugin still runs: an update never blocks a start.
            return HealthCheck(id: .plugin, ok: false, detail: detail, pluginState: state)
        case .current, .newerThanBundled, .unknown:
            return HealthCheck(id: .plugin, ok: true, detail: detail, pluginState: state)
        }
    }

    private func bundledPluginVersion() -> String? {
        Self.pluginVersion(manifest: bundledPluginManifest)
    }

    /// The `version` of a plugin manifest (`.claude-plugin/plugin.json`).
    public static func pluginVersion(manifest: URL?) -> String? {
        guard let manifest,
              let data = try? Data(contentsOf: manifest),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return root["version"] as? String
    }

    private func installedPluginVersion() -> String? {
        let url = home.appendingPathComponent(".claude/plugins/installed_plugins.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let plugins = root["plugins"] as? [String: Any],
              let entries = plugins[Self.pluginKey] as? [[String: Any]],
              let first = entries.first
        else { return nil }
        return first["version"] as? String ?? "unknown"
    }

    /// The Atlassian sign-in, then Jira through it.
    private func checkJira(_ config: AppConfig) async -> (signIn: HealthCheck, reachable: HealthCheck) {
        let site = config.jira.site.absoluteString
        do {
            _ = try signInLookup()
        } catch {
            let missing = if case let KeychainError.unexpected(status) = error {
                HealthCheck(
                    id: .jiraSignIn,
                    ok: false,
                    detail: "Keychain access was refused or failed (status \(status))",
                    fix: "Allow TicketPilot in the Keychain prompt, then choose Check again",
                    blocksStart: true
                )
            } else {
                HealthCheck(id: .jiraSignIn, ok: false, detail: "Not connected to Atlassian", blocksStart: true, needsSignIn: true)
            }
            return (missing, HealthCheck(id: .jiraReachable, ok: false, detail: "not checked: not connected"))
        }
        let connected = HealthCheck(id: .jiraSignIn, ok: true, detail: "Connected via Atlassian MCP")
        guard let jira else {
            return (connected, HealthCheck(id: .jiraReachable, ok: false, detail: "not checked: no Jira client"))
        }
        do {
            try await jira.checkCredentials()
            return (connected, HealthCheck(id: .jiraReachable, ok: true, detail: site))
        } catch .unauthorized, .notConnected {
            return (
                HealthCheck(
                    id: .jiraSignIn, ok: false, detail: "Atlassian refused the sign-in", blocksStart: true, needsSignIn: true
                ),
                HealthCheck(id: .jiraReachable, ok: true, detail: site)
            )
        } catch let .keychain(status) {
            return (
                HealthCheck(
                    id: .jiraSignIn,
                    ok: false,
                    detail: "Keychain access was refused or failed (status \(status))",
                    fix: "Allow TicketPilot in the Keychain prompt, then choose Check again",
                    blocksStart: true
                ),
                HealthCheck(id: .jiraReachable, ok: false, detail: "not checked: Keychain refused")
            )
        } catch let .refused(message) {
            return (
                HealthCheck(
                    id: .jiraSignIn,
                    ok: false,
                    detail: message,
                    fix: "Ask your Atlassian administrator to allow the Atlassian MCP server.",
                    blocksStart: true,
                    refusedByServer: true
                ),
                HealthCheck(id: .jiraReachable, ok: true, detail: site)
            )
        } catch {
            return (connected, unreachable(error))
        }
    }

    private func unreachable(_ error: JiraError) -> HealthCheck {
        let (detail, fix) = switch error {
        case .unreachable: ("Jira is unreachable", "Check the network or the VPN")
        case let .http(status): ("Jira answered unexpectedly", "Check jira.site in the config (HTTP \(status))")
        case let .refused(message), let .serverError(message): (message, "Check jira.site in the config")
        case let .keychain(status): ("Keychain access was refused or failed (status \(status))", "Allow TicketPilot in the Keychain prompt")
        case .invalidResponse, .unauthorized, .notConnected: ("Jira answered unexpectedly", "Check jira.site in the config")
        }
        return HealthCheck(id: .jiraReachable, ok: false, detail: detail, fix: fix, blocksStart: true)
    }

    private func checkMCP(claudePath: String?) -> HealthCheck {
        guard let claudePath else {
            return HealthCheck(id: .mcp, ok: false, detail: "claude not found")
        }
        // An app opened from the Finder has no shell PATH: a server started with `npx` or `uvx` would fail to
        // connect here while it works in the terminal. The usual tool folders come first.
        let folders = [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
            + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let arguments = ["PATH=" + folders.joined(separator: ":"), claudePath, "mcp", "list"]
        // From the home folder: from "/" (an app's folder), Claude Code sees neither the servers set up for
        // the home folder nor, the folder being untrusted, the state of the npx ones.
        guard let result = try? mcpRunner.run("/usr/bin/env", arguments, currentDirectory: home) else {
            return HealthCheck(id: .mcp, ok: false, detail: "could not list the MCP servers")
        }
        guard result.status == 0 else {
            let timedOut = result.error.contains("timed out after")
            return HealthCheck(
                id: .mcp, ok: false,
                detail: timedOut ? "claude mcp list took too long to answer" : "could not list the MCP servers"
            )
        }
        return Self.mcpCheck(listing: result.output)
    }

    /// What `claude mcp list` says of the servers step 1 reads with, tool by tool: one connected server
    /// is enough for a tool (another one of it failing is named, without a warning); a tool whose servers
    /// all fail is a warning; a tool not set up is only said, since not everyone has a design tool.
    static func mcpCheck(listing: String) -> HealthCheck {
        let servers = listing.split(whereSeparator: \.isNewline).compactMap { line -> (name: String, connected: Bool)? in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            // "Not checked (folder not trusted)" says nothing of the server: left out.
            guard !name.isEmpty, !line.contains("Not checked") else { return nil }
            return (name, line.range(of: #"\bConnected\b"#, options: .regularExpression) != nil)
        }
        var parts: [String] = []
        var warns = false
        func describe(_ tool: (name: String, word: String)) -> Bool {
            let mine = servers.filter { $0.name.lowercased().contains(tool.word) }
            guard !mine.isEmpty else { return false }
            let failing = mine.filter { !$0.connected }.map(\.name)
            if failing.count == mine.count {
                warns = true
                parts.append("\(tool.name) not connected (\(failing.joined(separator: ", ")))")
            } else if failing.isEmpty {
                parts.append("\(tool.name) connected")
            } else {
                parts.append("\(tool.name) connected (\(failing.joined(separator: ", ")) not connected)")
            }
            return true
        }
        if !describe(ticketTool) { parts.append("no Atlassian server") }
        let designs = designTools.filter { describe($0) }
        if designs.isEmpty { parts.append("no design tool") }
        return HealthCheck(id: .mcp, ok: !warns, detail: parts.joined(separator: " · "))
    }

    /// Whether every repo folder is there: how many, or the ones missing. Settings › Repositories lists
    /// each repo.
    private func checkRepoPaths(_ config: AppConfig) -> HealthCheck {
        let missing = config.repos
            .filter { !FileManager.default.fileExists(atPath: ($0.path as NSString).expandingTildeInPath) }
            .map(\.name)
        let count = config.repos.count
        return HealthCheck(
            id: .repoPaths,
            ok: missing.isEmpty,
            detail: missing.isEmpty
                ? "\(count) \(count == 1 ? "repository" : "repositories") found"
                : "Path not found for: " + missing.joined(separator: ", "),
            blockedRepos: missing
        )
    }

    private func checkDiskSpace() -> HealthCheck {
        guard let free = freeBytes() else {
            return HealthCheck(id: .diskSpace, ok: true, detail: "unknown")
        }
        let gigabytes = String(format: "%.1f", Double(free) / 1_073_741_824)
        if free < Self.lowDiskBytes {
            return HealthCheck(id: .diskSpace, ok: false, detail: "Only \(gigabytes) GB free")
        }
        return HealthCheck(id: .diskSpace, ok: true, detail: "\(gigabytes) GB free")
    }
}
