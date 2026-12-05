import AppKit
import SwiftUI
import TicketPilotCore

/// The panel under the menu bar item: the state at a glance, the runs, the tickets to do, and the setup fix.
struct PanelView: View {
    let model: AppModel

    private nonisolated static let listSpace = "panelList"
    private static let listEnd = "listEnd"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var listHeight: CGFloat = 0
    /// Where the list's content ends, measured in its scroll view: below its bottom, "More below" shows.
    @State private var contentBottom: CGFloat = 0
    @State private var host = HostWindow()

    /// Beyond this, the runs and tickets scroll: most of the screen the panel is on.
    private var maxListHeight: CGFloat {
        PanelFrame.maxListHeight(visibleScreenHeight: (host.window?.screen ?? NSScreen.main)?.visibleFrame.height)
    }

    private var viewportHeight: CGFloat {
        min(max(listHeight, 1), maxListHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let status = model.status {
                top(status)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                Divider()
            }
            if hasList {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            list
                                .padding(12)
                            Color.clear
                                .frame(height: 0)
                                .id(Self.listEnd)
                        }
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
                        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.listSpace)).maxY }) {
                            contentBottom = $0
                        }
                    }
                    .coordinateSpace(name: Self.listSpace)
                    .frame(height: viewportHeight)
                    .overlay(alignment: .bottom) {
                        if PanelFrame.hasMoreBelow(contentBottom: contentBottom, viewportHeight: viewportHeight) {
                            moreBelowButton { withAnimation { proxy.scrollTo(Self.listEnd, anchor: .bottom) } }
                        }
                    }
                }
            } else if let empty = model.emptyListText {
                Text(empty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            }
            Divider()
            footer
        }
        .frame(width: 300)
        // The panel takes its content's height, and its window follows it (`HostWindow.fit`).
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { host.fit(contentHeight: $0) }
        // Top-aligned, should the window be taller for a moment: never a gap under the menu bar.
        .frame(maxHeight: .infinity, alignment: .top)
        // In dark, the light windows behind the translucent panel show through as an uneven grey: the icon's
        // night blue, near opaque, keeps it even. Light stays as the system draws it.
        .background { if colorScheme == .dark { Brand.night.opacity(0.96) } }
        .background(HostWindowReader(host: host))
        // The panel's window becomes key each time the panel opens, and stops being key when it closes.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let window = host.window, note.object as? NSWindow === window {
                model.panelOpened()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if let window = host.window, note.object as? NSWindow === window {
                model.panelClosed()
            }
        }
    }

    /// Over the bottom of the list while some of it is out of sight: a ticket under the runs is never missed.
    private func moreBelowButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("More below", systemImage: "chevron.down")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
        .help("Scroll to the end of the list")
        .accessibilityLabel("More below, scroll to the end of the list")
    }

    private var hasList: Bool {
        model.todo.newSection != nil || !model.runGroups.isEmpty || !model.todo.sections.isEmpty
    }

    /// Closes the panel, then acts: an alert, a window or another app comes next. Should `dismiss` leave
    /// the panel on screen, its window is closed directly.
    private func closing(_ action: @escaping @MainActor () -> Void) -> () -> Void {
        {
            dismiss()
            let host = host
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(50))
                if let window = host.window, window.isVisible { window.close() }
                action()
            }
        }
    }

    // MARK: - Header and status

    private var header: some View {
        HStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text("TicketPilot")
                .font(.headline)
            Spacer()
            Menu {
                Button("About TicketPilot", action: closing(model.showAbout))
                Button("Settings…", action: closing(model.showSettings))
                    .keyboardShortcut(",")
                Button("Send feedback", action: closing(model.sendFeedback))
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(Rectangle())
            .accessibilityLabel("Settings and more")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
    }

    /// Reads the assigned tickets again at once (⌘R); a spinner while Jira answers. The panel stays open.
    @ViewBuilder
    private var refreshButton: some View {
        let busy = model.refreshingTickets || model.checkingSetup
        Button(action: model.refreshTickets) {
            if busy {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .buttonStyle(.borderless)
        .disabled(busy)
        .keyboardShortcut("r")
        .frame(minWidth: 28, minHeight: 28)
        .contentShape(Rectangle())
        .help("Refresh the tickets assigned to you")
        .accessibilityLabel(busy ? "Refreshing the tickets" : "Refresh the tickets")
    }

    /// The refresh button and when the tickets were last read, once Jira can be read; Quit, always in sight,
    /// as in the other menu bar apps.
    private var footer: some View {
        HStack(spacing: 2) {
            if model.readsJira {
                refreshButton
                if let freshness = model.ticketsFreshness {
                    Text(freshness)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.callout)
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")
        }
        .padding(.leading, 4)
        .padding(.trailing, 12)
        .padding(.vertical, 2)
    }

    /// What the user must act on: one line for tickets that need them, or a banner that holds the setup's
    /// fix button.
    @ViewBuilder
    private func top(_ status: PanelStatus) -> some View {
        let text = VStack(alignment: .leading, spacing: 2) {
            Text(status.headline)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let subtitle = status.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        if status.needsSetup, model.signingIn || model.setupProblemTitle != nil {
            VStack(alignment: .leading, spacing: 8) {
                text
                if model.signingIn {
                    // Stays open: the sign-in goes on in the browser.
                    Button("Cancel", action: model.cancelSignIn)
                        .accessibilityLabel("Cancel the Atlassian sign-in")
                } else if let title = model.setupProblemTitle {
                    setupButton(title)
                }
            }
            .padding(10)
            .modifier(SetupCardBackground())
            .accessibilityElement(children: .contain)
        } else {
            text
        }
    }

    // MARK: - Runs and tickets

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let new = model.todo.newSection {
                ticketSection(new)
            }
            ForEach(model.runGroups, id: \.section) { group in
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(group.section.title)
                    ForEach(group.lines, id: \.runID, content: runCard)
                }
            }
            ForEach(model.todo.sections, id: \.title, content: ticketSection)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ticketSection(_ section: TodoSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(section.title)
            VStack(spacing: 0) {
                ForEach(Array(section.issues.enumerated()), id: \.element.id) { index, issue in
                    if index > 0 { Divider().padding(.leading, 10) }
                    ticketRow(issue)
                }
            }
            .modifier(CardBackground())
        }
    }

    private func runCard(_ line: RunLine) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                // The title takes the card's width (two lines at most): the buttons sit below the text.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(line.title)
                            .font(.callout.weight(.semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if line.isStuck {
                            StuckTag()
                        }
                    }
                    .accessibilityElement(children: .combine)
                    runMenu(line)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.context)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let step = line.waitingStep {
                        Text(step)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    Text(line.detail)
                        .font(.callout)
                        .foregroundStyle(line.section == .needsYou ? .primary : .secondary)
                        .lineLimit(line.section == .needsYou ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .accessibilityElement(children: .combine)
            }
            if let filled = line.filledSteps {
                StepDotsButton(model: model, filled: filled, progressDescription: line.progressDescription ?? "")
            }
            if model.releasing.contains(line.runID) {
                removingRow
            } else {
                actionRow(line)
            }
        }
        .padding(10)
        .modifier(CardBackground())
        .opacity(model.releasing.contains(line.runID) ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.isStuck ? "\(line.name), maybe stuck" : line.name)
    }

    /// In place of the buttons while the worktree, the branches and the run file are deleted (a large
    /// worktree takes a while).
    private var removingRow: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text("Removing…")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Removing")
    }

    /// Under the card's text: "Review in <git client>" for a finished run on the left, the session button on
    /// the right.
    private func actionRow(_ line: RunLine) -> some View {
        // A test-only run has no commit to review.
        let gitClient = line.section == .reportReady && model.hasWorktree(runID: line.runID) && !model.isTestOnly(runID: line.runID)
            ? model.gitClient : nil
        return HStack(spacing: 6) {
            if let gitClient {
                Button(action: closing { model.reviewInGitClient(runID: line.runID) }) {
                    Text("Review in \(gitClient)")
                        .lineLimit(1)
                        .fixedSize()
                }
                .buttonStyle(.brandSecondary)
                .help("Opens the worktree in \(gitClient), to review its commits")
                .accessibilityLabel("Review \(line.name) in \(gitClient)")
            }
            Spacer(minLength: 0)
            sessionButton(line)
        }
        .padding(.top, 2)
    }

    /// The card's "⋯": open the worktree in its editor, show it in the Finder with its size, and remove the
    /// run: released once finished, abandoned before.
    @ViewBuilder
    private func runMenu(_ line: RunLine) -> some View {
        let editor = model.editors[line.runID]
        let finderTitle = model.showInFinderTitle(runID: line.runID)
        let releaseTitle = model.releaseTitle(runID: line.runID)
        // "Read the report" shows the report: the conversation of a finished run is opened from here.
        let opensConversation = line.section == .reportReady
        if !model.releasing.contains(line.runID), editor != nil || finderTitle != nil || releaseTitle != nil || opensConversation {
            Menu {
                if opensConversation {
                    Button("Open the session", action: closing { model.openConversation(runID: line.runID) })
                        .accessibilityLabel("Open the session of \(line.name)")
                }
                if let editor {
                    Button("Open in \(editor.app)", action: closing { model.openInEditor(runID: line.runID) })
                        .accessibilityLabel("Open \(line.name) in \(editor.app)")
                }
                if let finderTitle {
                    Button(finderTitle, action: closing { model.revealWorktree(runID: line.runID) })
                        .accessibilityLabel("\(finderTitle), \(line.name)")
                }
                if let title = releaseTitle {
                    Divider()
                    Button(action: closing { model.release(runID: line.runID) }) {
                        Label(title, systemImage: model.hasWorktree(runID: line.runID) ? "arrow.triangle.branch" : "xmark.circle")
                    }
                    .accessibilityLabel("\(title.dropLast()) \(line.name)")
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: 24, minHeight: 24)
            .contentShape(Rectangle())
            .accessibilityLabel("More for \(line.name)")
        }
    }

    private func sessionButton(_ line: RunLine) -> some View {
        Button(action: closing { model.openSession(runID: line.runID) }) {
            Text(line.sessionButton)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.brand)
        .help("Opens the session in your terminal")
        .accessibilityLabel("\(line.sessionButton), \(line.name)")
    }

    private func ticketRow(_ issue: JiraIssue) -> some View {
        let reason = model.startBlockReason(issue)
        return HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.summary)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(issue.summary)
                Text(model.todoContext(issue))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Menu {
                Button("Open in Jira", action: closing { model.openInJira(issue) })
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(Rectangle())
            .accessibilityLabel("More for \(issue.key)")
            let starting = model.isStarting(issue)
            Button(starting ? "Starting…" : "Start", action: closing { model.startTicket(issue) })
                .buttonStyle(.brand)
                .disabled(reason != nil || starting)
                .help(starting ? "Starting \(issue.key): its session is opening" : reason ?? "Start \(issue.key)")
                .accessibilityLabel(starting ? "Starting \(issue.key)" : "Start \(issue.key)")
                .accessibilityHint(reason.map { "Unavailable: \($0)" } ?? "")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Start", action: closing { model.startTicket(issue) })
                .disabled(reason != nil || model.isStarting(issue))
            Button("Open in Jira", action: closing { model.openInJira(issue) })
        }
    }

    // MARK: - Setup

    private func setupButton(_ title: String) -> some View {
        // Copying a fix or checking again keeps the panel open, to show "Copied ✓" or the new state.
        let staysOpen = switch model.setupProblem?.action {
        case .copyFix, .checkAgain: true
        default: false
        }
        return Button(title, action: staysOpen ? model.fixSetupProblem : closing(model.fixSetupProblem))
            .buttonStyle(.brand)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel(title == "Copied ✓" ? "Copied" : title.replacingOccurrences(of: " →", with: ""))
    }
}

/// The panel's own window: to close it should `dismiss` not, and to fit it to its content.
@MainActor
private final class HostWindow {
    weak var window: NSWindow? {
        didSet { fit() }
    }

    private var contentHeight: CGFloat = 0

    /// `MenuBarExtra` grows its window to taller content but never shrinks it, and centres shorter content
    /// in it: a gap under the menu bar and a blank band at the bottom. The window takes the content's
    /// height instead, its top edge where AppKit put it.
    func fit(contentHeight: CGFloat) {
        self.contentHeight = contentHeight
        fit()
    }

    private func fit() {
        guard let window, let frame = PanelFrame.fitted(window.frame, contentHeight: contentHeight) else { return }
        window.setFrame(frame, display: true)
        DebugPanel.log("fitted to \(contentHeight)")
    }
}

private struct HostWindowReader: NSViewRepresentable {
    let host: HostWindow

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.host = host
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        var host: HostWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            host?.window = window
        }
    }
}

private struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// "Maybe stuck": the text in the primary colour for contrast, the orange only on the symbol.
private struct StuckTag: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Brand.orange)
                .accessibilityHidden(true)
            Text("Maybe stuck")
                .foregroundStyle(.primary)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(Brand.orange.opacity(0.18), in: Capsule())
    }
}

private enum Card {
    static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
}

/// A card of the panel. On the night blue, a touch lighter and outlined so that it stands out from the
/// background, more so with Increase Contrast; in light, the system's grey as before.
private struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let dark = colorScheme == .dark
        let increased = contrast == .increased
        return content
            .background(dark ? Color.white.opacity(increased ? 0.14 : 0.08) : Color.primary.opacity(0.06), in: Card.shape)
            .overlay(Card.shape.strokeBorder(dark ? Color.white.opacity(increased ? 0.25 : 0.1) : .clear, lineWidth: 1))
    }
}

/// The setup card ("Almost there!"). On the night blue, an orange tint turns a muddy mauve: an opaque
/// neutral card outlined in orange keeps it warm; in light, the orange tint as before.
private struct SetupCardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let dark = colorScheme == .dark
        return content
            .background(dark ? Brand.setupCard : Brand.orange.opacity(0.12), in: Card.shape)
            .overlay(Card.shape.strokeBorder(Brand.orange.opacity(dark ? 0.4 : 0.3), lineWidth: 1))
    }
}

/// One dot per step of the plugin, filled up to the current one, each with its step as tooltip; one
/// VoiceOver element whose value is "Step N of 10, <phrase>".
/// The progress dots; a click shows, in a bubble attached to them, what each step does and where the run is.
private struct StepDotsButton: View {
    let model: AppModel
    let filled: Int
    let progressDescription: String
    @State private var showsSteps = false

    var body: some View {
        Button { showsSteps.toggle() } label: {
            StepDots(filled: filled, total: RunLine.stepCount)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Progress")
        .accessibilityValue(progressDescription)
        .accessibilityHint("Shows what each step does")
        .popover(isPresented: $showsSteps, arrowEdge: .bottom) {
            StepsPopover(model: model, current: filled)
                .nightText()
                .nightPresentation()
        }
    }
}

/// The ten steps of a run: done, current or to come, each with what it does; a step a setting turns off
/// says so.
private struct StepsPopover: View {
    let model: AppModel
    let current: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(StepCatalog.steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(step.number)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(step.number). \(step.title)")
                            .font(.callout.weight(step.number == current ? .semibold : .regular))
                            .foregroundStyle(step.number > current ? .secondary : .primary)
                        Text(step.sentence)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let off = offNote(step.setting) {
                            Text(off)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .italic()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(state(step.number))
            }
            Text("Set in Settings › Workflow, for the next runs.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 340)
    }

    @ViewBuilder
    private func marker(_ number: Int) -> some View {
        if number < current {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.orange)
        } else if number == current {
            Image(systemName: "circle.inset.filled").foregroundStyle(Brand.orange)
        } else {
            Image(systemName: "circle").foregroundStyle(.secondary)
        }
    }

    private func state(_ number: Int) -> String {
        number < current ? "Done" : number == current ? "Current step" : "To come"
    }

    private func offNote(_ setting: ConfigEditor.WorkflowFlag?) -> String? {
        switch setting {
        case .comparePlatforms: model.comparesPlatforms ? nil : "Off in your settings: only the ticket's repo."
        case .testInApp: model.testsInApp ? nil : "Off in your settings: left to you."
        case nil: nil
        }
    }
}

private struct StepDots: View {
    let filled: Int
    let total: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<total, id: \.self) { index in
                Group {
                    if index < filled {
                        Circle().fill(Brand.orange)
                    } else {
                        Circle().strokeBorder(.secondary, lineWidth: 1)
                    }
                }
                .frame(width: 6, height: 6)
                // A larger area under the pointer, for the tooltip.
                .padding(.horizontal, 2)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .help("Step \(index + 1): \(RunLine.stepPhrase(index + 1))")
            }
        }
    }
}
