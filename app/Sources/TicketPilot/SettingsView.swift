import SwiftUI
import TicketPilotCore

/// The Settings window: the config file, Open at login, the appearance, the terminal, the workflow, the Jira connection, and
/// every setup check.
struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Config") {
                HStack(spacing: 8) {
                    Text(model.configFilePath)
                        .textSelection(.enabled)
                        .truncationMode(.middle)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Open", action: model.openConfigFile)
                        .accessibilityLabel("Open the config file")
                    Button("Show in Finder", action: model.showConfigFileInFinder)
                        .accessibilityLabel("Show the config file in Finder")
                }
                .controlSize(.small)
                .disabled(!model.configFileExists)
            }
            RepositoriesSection(model: model)
            Section {
                Toggle("Open at login", isOn: $model.openAtLogin)
                    .disabled(!model.hasBundle)
                    .accessibilityHint(model.hasBundle ? "" : "Only available when TicketPilot runs from its app")
                Toggle("Play a sound when TicketPilot needs you", isOn: $model.playsSound)
                    .disabled(!model.hasBundle)
                    .accessibilityHint(model.hasBundle ? "" : "Only available when TicketPilot runs from its app")
                VStack(alignment: .leading, spacing: 2) {
                    Button("Send a test notification", action: model.sendTestNotification)
                        .disabled(!model.hasBundle)
                    if let status = model.notificationStatus {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onAppear(perform: model.refreshNotificationStatus)
                Picker("Appearance", selection: $model.appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                Picker("Terminal", selection: $model.terminalChoiceName) {
                    Text("Automatic (\(model.automaticTerminal?.appName ?? "…"))")
                        .tag(String?.none)
                    ForEach(model.terminalOptions, id: \.self) { name in
                        Text(name).tag(String?.some(name))
                    }
                }
                .disabled(model.configError != nil)
                .accessibilityHint(model.configError == nil ? "" : "Fix the config first, see Diagnostics")
            } footer: {
                Text("Sessions open in this terminal. The choice is saved as terminal_app in your config.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            WorkflowSection(model: model)
            JiraSection(model: model)
            Section("Diagnostics") {
                if let configError = model.configError {
                    CheckRow(ok: false, title: "Config", detail: configError)
                } else if model.health.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking…")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(model.health) { check in
                    CheckRow(
                        ok: check.ok,
                        title: check.id.title,
                        detail: check.detail,
                        fix: check.fix
                    ) {
                        if check.id == .jiraSignIn, !check.ok, check.needsSignIn {
                            Button("Connect…", action: model.connectAtlassian)
                                .disabled(model.signingIn)
                                .accessibilityLabel("Connect Jira")
                        } else if let state = check.pluginState, state.needsInstall, model.health.claudePath != nil {
                            Button(state == .missing ? "Install…" : "Update…") { model.installPlugin(state) }
                                .disabled(model.installingPlugin)
                                .accessibilityLabel(state == .missing ? "Install the plugin" : "Update the plugin")
                        } else if check.fix != nil {
                            Button(model.copiedFix == check.id ? "Copied ✓" : "Copy fix command") {
                                model.copyFix(of: check)
                            }
                            .accessibilityLabel(
                                model.copiedFix == check.id ? "Copied" : "Copy fix command for \(check.id.title)"
                            )
                        }
                    }
                }
            }
            Section {
                HStack {
                    if model.checkingSetup {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking…")
                            .foregroundStyle(.secondary)
                    } else if let checked = model.lastSetupCheck {
                        Text("Checked at \(checked.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check again", action: model.runDoctor)
                        .disabled(model.checkingSetup)
                }
                .accessibilityElement(children: .contain)
            }
        }
        .formStyle(.grouped)
        // The window's background shows: the night blue in dark (`ClosableWindow`).
        .scrollContentBackground(.hidden)
        .frame(width: 480)
        .frame(minHeight: 420, idealHeight: 640)
    }
}

/// The Atlassian sign-in Jira is read through: connected or not, with Connect, Cancel or Disconnect.
private struct JiraSection: View {
    let model: AppModel

    var body: some View {
        Section {
            HStack(spacing: 8) {
                if model.signingIn {
                    ProgressView()
                        .controlSize(.small)
                    Text("Waiting for Atlassian sign-in…")
                    Spacer(minLength: 8)
                    Button("Cancel", action: model.cancelSignIn)
                        .accessibilityLabel("Cancel the Atlassian sign-in")
                } else if model.hasAtlassianSignIn {
                    Text(model.jiraAccount.map { "Connected as \($0)" } ?? "Connected via Atlassian MCP")
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button("Disconnect", action: model.disconnectJira)
                        .accessibilityLabel("Disconnect Jira")
                } else {
                    Text("Not connected")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Connect Jira…", action: model.connectAtlassian)
                }
            }
            .controlSize(.small)
        } header: {
            Text("Jira")
        } footer: {
            Text("Signed in through the Atlassian MCP server. The sign-in stays in your Mac's Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        // Without a config the sign-in is what creates it: only a broken file disables the section.
        .disabled(model.configIsBroken)
    }
}

/// The repositories of the config: one row each, with a remove button, and "Add a repository…".
private struct RepositoriesSection: View {
    let model: AppModel

    var body: some View {
        Section {
            ForEach(model.repositories, id: \.name) { repo in
                let path = (repo.path as NSString).abbreviatingWithTildeInPath
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(URL(fileURLWithPath: repo.path).lastPathComponent)
                        Text(RepoName.summary(of: repo))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .help(path)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(path)
                    Spacer(minLength: 8)
                    Button {
                        model.removeRepository(named: repo.name)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(RepoName.display(repo.name))")
                }
            }
            Button("Add repositories…", action: model.addRepository)
                .controlSize(.small)
                .disabled(model.configError != nil)
        } header: {
            Text("Repositories")
        } footer: {
            Text("The checkouts TicketPilot works in. Removing one never touches its folder.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CheckRow<Actions: View>: View {
    let ok: Bool
    let title: String
    let detail: String
    var fix: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // A failed check is something to set up, not an alarm: orange, never red.
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Color(nsColor: .systemGreen) : Brand.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let fix {
                    Text(fix)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(ok ? "Passed" : "To fix")
            Spacer(minLength: 8)
            actions
                .controlSize(.small)
        }
        .accessibilityElement(children: .contain)
    }
}

extension CheckRow where Actions == EmptyView {
    init(ok: Bool, title: String, detail: String) {
        self.init(ok: ok, title: title, detail: detail, fix: nil) { EmptyView() }
    }
}

/// How a run goes: the `JIRA: <KEY>` line of the commits, and the steps window with the optional parts.
private struct WorkflowSection: View {
    @Bindable var model: AppModel

    var body: some View {
        Section {
            Picker("JIRA line in the commits", selection: $model.jiraLineChoice) {
                Text("Ask at the go").tag(JiraLine.ask)
                Text("Always").tag(JiraLine.always)
                Text("Never").tag(JiraLine.never)
            }
            .disabled(model.configError != nil)
            .accessibilityHint(model.configError == nil ? "" : "Fix the config first, see Diagnostics")
            Button("Show the steps…", action: model.showSteps)
                .accessibilityHint("What each step of a run does, with the settings of its optional parts")
        } header: {
            Text("Workflow")
        } footer: {
            Text("Saved in your config. Applies to the next runs.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
