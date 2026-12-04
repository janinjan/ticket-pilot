import Foundation

public enum ConfigError: Error, Equatable {
    case missing(path: String)
    case invalid(String)
}

/// The Jira site, read through the Atlassian sign-in (the Atlassian Remote MCP server). An older config's
/// `email`, `auth` and `keychain_service` are ignored: there is no API token.
public struct JiraSettings: Decodable, Sendable {
    public var site: URL

    private enum CodingKeys: String, CodingKey {
        case site
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        site = try container.decode(URL.self, forKey: .site)
    }
}

public struct MatchRules: Decodable, Sendable, Hashable {
    public var titlePrefixes: [String]
    public var labels: [String]
    public var components: [String]

    private enum CodingKeys: String, CodingKey {
        case titlePrefixes = "title_prefixes"
        case labels, components
    }

    public init(titlePrefixes: [String] = [], labels: [String] = [], components: [String] = []) {
        self.titlePrefixes = titlePrefixes
        self.labels = labels
        self.components = components
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        titlePrefixes = try container.decodeIfPresent([String].self, forKey: .titlePrefixes) ?? []
        labels = try container.decodeIfPresent([String].self, forKey: .labels) ?? []
        components = try container.decodeIfPresent([String].self, forKey: .components) ?? []
    }
}

public struct RepoConfig: Decodable, Sendable, Hashable {
    public var name: String
    public var path: String
    public var mainBranch: String
    /// `gerrit` or `github`; nil when unknown (the report then gives the branch with no command to send it).
    public var review: String?
    public var match: MatchRules
    /// The app the menu bar app opens a run's worktree in; else chosen by the project type.
    public var editor: String?
    /// The folders of guidelines the plugin reads for this repo, as written in the config.
    public var guidelines: [String]

    private enum CodingKeys: String, CodingKey {
        case name, path, review, match, editor, guidelines
        case mainBranch = "main_branch"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        path = try container.decode(String.self, forKey: .path)
        mainBranch = try container.decode(String.self, forKey: .mainBranch)
        review = try container.decodeIfPresent(String.self, forKey: .review)
        match = try container.decodeIfPresent(MatchRules.self, forKey: .match) ?? MatchRules()
        editor = try container.decodeIfPresent(String.self, forKey: .editor)
        guidelines = try container.decodeIfPresent([String].self, forKey: .guidelines) ?? []
    }
}

/// `jira_line` in the config: whether the commits get a `JIRA: <KEY>` line.
public enum JiraLine: String, Decodable, Sendable, CaseIterable {
    /// The go asks (the default).
    case ask
    case always
    case never
}

public struct AppConfig: Decodable, Sendable {
    public var jira: JiraSettings
    public var repos: [RepoConfig]
    public var pollMinutes: Int
    public var readyStatuses: [String]
    /// Jira statuses of Jira's "in progress" category that mean the work is finished ("To Deliver"):
    /// such a ticket is not listed as in progress.
    public var finishedStatuses: [String]
    public var terminalApp: String?
    /// The git client a finished run is reviewed in; else the first known one installed.
    public var gitClient: String?
    public var permissionMode: String?
    public var stuckMinutes: [String: Int]
    /// Whether the go asks for the `JIRA: <KEY>` line of the commits, or applies it always or never.
    public var jiraLine: JiraLine
    /// Whether a run looks for the twin tickets and the code of the other platforms.
    public var comparePlatforms: Bool
    /// Whether a finished run offers the test in the app.
    public var testInApp: Bool

    private enum CodingKeys: String, CodingKey {
        case jira, repos
        case pollMinutes = "poll_minutes"
        case readyStatuses = "ready_statuses"
        case finishedStatuses = "finished_statuses"
        case terminalApp = "terminal_app"
        case gitClient = "git_client"
        case permissionMode = "permission_mode"
        case stuckMinutes = "stuck_minutes"
        case jiraLine = "jira_line"
        case comparePlatforms = "compare_platforms"
        case testInApp = "test_in_app"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jira = try container.decode(JiraSettings.self, forKey: .jira)
        repos = try container.decode([RepoConfig].self, forKey: .repos)
        pollMinutes = try container.decodeIfPresent(Int.self, forKey: .pollMinutes) ?? 5
        readyStatuses = try container.decodeIfPresent([String].self, forKey: .readyStatuses) ?? ["To Start"]
        finishedStatuses = try container.decodeIfPresent([String].self, forKey: .finishedStatuses) ?? ["To Deliver"]
        terminalApp = try container.decodeIfPresent(String.self, forKey: .terminalApp)
        gitClient = try container.decodeIfPresent(String.self, forKey: .gitClient)
        permissionMode = try container.decodeIfPresent(String.self, forKey: .permissionMode)
        stuckMinutes = try container.decodeIfPresent([String: Int].self, forKey: .stuckMinutes) ?? [:]
        jiraLine = (try? container.decodeIfPresent(JiraLine.self, forKey: .jiraLine)) ?? .ask
        comparePlatforms = (try? container.decodeIfPresent(Bool.self, forKey: .comparePlatforms)) ?? true
        testInApp = (try? container.decodeIfPresent(Bool.self, forKey: .testInApp)) ?? true
    }

    public static func load(from url: URL) throws(ConfigError) -> AppConfig {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw .missing(path: url.path)
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            throw .invalid("\(url.path): \(error)")
        }
    }
}

extension JiraSettings {
    /// The page of an issue on the Jira site.
    public func browseURL(key: String) -> URL {
        site.appendingPathComponent("browse").appendingPathComponent(key)
    }
}

extension RepoConfig {
    /// `path` with a leading `~` expanded, as a shell would not expand it once quoted.
    public var expandedPath: String {
        (path as NSString).expandingTildeInPath
    }
}
