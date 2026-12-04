import Foundation
import Testing
@testable import TicketPilotCore

struct AppConfigTests {
    private func writeTemp(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-\(UUID().uuidString).json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func test_decodesExampleConfig() throws {
        let example = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../config.example.json")
            .standardizedFileURL
        let config = try AppConfig.load(from: example)
        #expect(config.repos.map(\.name) == ["ios", "android", "web"])
        #expect(config.repos[0].match.titlePrefixes == ["[iOS]"])
        #expect(config.pollMinutes == 5)
        #expect(config.readyStatuses == ["To Start"])
        #expect(config.terminalApp == "Terminal")
        #expect(config.gitClient == "GitHub Desktop")
        #expect(config.repos[0].editor == "Xcode")
        #expect(config.repos[1].editor == nil)
        #expect(config.jiraLine == .ask)
        #expect(config.comparePlatforms)
        #expect(config.testInApp)
    }

    @Test func test_workflowSettingsAreRead() throws {
        let config = try AppConfig.load(from: writeTemp("""
        {"jira": {"site": "https://example.atlassian.net"}, "repos": [],
         "jira_line": "never", "compare_platforms": false, "test_in_app": false}
        """))
        #expect(config.jiraLine == .never)
        #expect(!config.comparePlatforms)
        #expect(!config.testInApp)
    }

    /// `tp config-check` reports a mistyped value; the app reads the default instead of failing.
    @Test func test_aMistypedWorkflowSettingReadsAsItsDefault() throws {
        let config = try AppConfig.load(from: writeTemp("""
        {"jira": {"site": "https://example.atlassian.net"}, "repos": [],
         "jira_line": "maybe", "compare_platforms": "no", "test_in_app": 0}
        """))
        #expect(config.jiraLine == .ask)
        #expect(config.comparePlatforms)
        #expect(config.testInApp)
    }

    /// Only the site is read: an older config's email and keychain_service are ignored.
    @Test func test_onlyTheJiraSiteIsNeeded() throws {
        for jira in [
            #"{"site":"https://acme.atlassian.net"}"#,
            #"{"site":"https://acme.atlassian.net","email":"a@b.c","keychain_service":"old"}"#,
        ] {
            let url = try writeTemp(#"{"jira":\#(jira),"repos":[]}"#)
            defer { try? FileManager.default.removeItem(at: url) }
            #expect(try AppConfig.load(from: url).jira.site.host == "acme.atlassian.net")
        }
    }

    @Test func test_defaultsWhenOptionalKeysAreMissing() throws {
        let url = try writeTemp("""
        {"jira": {"site": "https://example.atlassian.net", "email": "a@example.com",
                  "keychain_service": "svc"},
         "repos": [{"name": "ios", "path": "/p", "main_branch": "main", "review": "github"}]}
        """)
        let config = try AppConfig.load(from: url)
        #expect(config.pollMinutes == 5)
        #expect(config.readyStatuses == ["To Start"])
        #expect(config.finishedStatuses == ["To Deliver"])
        #expect(config.terminalApp == nil)
        #expect(config.gitClient == nil)
        #expect(config.permissionMode == nil)
        #expect(config.stuckMinutes == [:])
        #expect(config.repos[0].match.labels == [])
        #expect(config.jiraLine == .ask)
        #expect(config.comparePlatforms)
        #expect(config.testInApp)

        let overridden = try AppConfig.load(from: writeTemp("""
        {"jira": {"site": "https://example.atlassian.net", "email": "a@example.com",
                  "keychain_service": "svc"},
         "repos": [], "poll_minutes": 2, "ready_statuses": ["Ready"], "finished_statuses": [],
         "terminal_app": "iTerm", "permission_mode": "plan",
         "stuck_minutes": {"app_test": 90, "plan": 30}}
        """))
        #expect(overridden.pollMinutes == 2)
        #expect(overridden.readyStatuses == ["Ready"])
        #expect(overridden.finishedStatuses == [])
        #expect(overridden.terminalApp == "iTerm")
        #expect(overridden.permissionMode == "plan")
        #expect(overridden.stuckMinutes == ["app_test": 90, "plan": 30])
    }

    @Test func test_missingFileThrowsMissing() {
        let url = URL(fileURLWithPath: "/tmp/tp-does-not-exist-\(UUID().uuidString).json")
        #expect(throws: ConfigError.missing(path: url.path)) {
            try AppConfig.load(from: url)
        }
    }

    @Test func test_invalidJSONThrowsInvalid() throws {
        let url = try writeTemp("{ not json")
        do {
            _ = try AppConfig.load(from: url)
            Issue.record("expected an error")
        } catch {
            guard case .invalid = error else {
                Issue.record("expected .invalid, got \(error)")
                return
            }
        }
    }

    @Test func test_pathsFollowEnvironmentOverrides() {
        let home = URL(fileURLWithPath: "/Users/someone")
        let overridden = StatePaths(
            environment: ["TICKET_PILOT_HOME": "/tmp/tp", "TICKET_PILOT_CONFIG": "/tmp/c.json"],
            home: home
        )
        #expect(overridden.runsDirectory.path == "/tmp/tp/runs")
        #expect(overridden.appDirectory.path == "/tmp/tp/app")
        #expect(overridden.configFile.path == "/tmp/c.json")

        let plain = StatePaths(environment: [:], home: home)
        #expect(plain.stateHome.path == "/Users/someone/Library/Application Support/ticket-pilot")
        #expect(plain.configFile.path == "/Users/someone/.config/ticket-pilot/config.json")
    }

    @Test func test_browseURLAndExpandedPath() throws {
        let url = try writeTemp("""
        {"jira": {"site": "https://example.atlassian.net", "email": "a@example.com", "keychain_service": "svc"},
         "repos": [{"name": "ios", "path": "~/repos/ios", "main_branch": "main", "review": "github"}]}
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let config = try AppConfig.load(from: url)
        #expect(config.jira.browseURL(key: "ABC-1").absoluteString == "https://example.atlassian.net/browse/ABC-1")
        #expect(config.repos[0].expandedPath == NSHomeDirectory() + "/repos/ios")
    }

    /// Jira is only read through the Atlassian sign-in: an older config's `auth` key is ignored.
    @Test func test_anOldJiraAuthKeyIsIgnored() throws {
        for auth in ["mcp", "api_token", "password"] {
            let config = try AppConfig.load(from: try writeTemp("""
            {"jira": {"site": "https://example.atlassian.net", "email": "a@example.com",
                      "keychain_service": "svc", "auth": "\(auth)"}, "repos": []}
            """))
            #expect(config.jira.site.host == "example.atlassian.net")
        }
    }
}
