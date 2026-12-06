import AppKit
import TicketPilotCore

/// Modal alerts. The app is brought to the front first, as a menu bar app is never active.
@MainActor
enum Alerts {
    static func show(_ text: AlertText) {
        let alert = NSAlert()
        alert.messageText = text.title
        alert.informativeText = text.message
        present(alert)
    }

    /// Asks before doing what `text` describes; true when the user chose `button`. A `destructive` button
    /// is shown in red.
    static func confirm(_ text: AlertText, button: String, destructive: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = text.title
        alert.informativeText = text.message
        alert.addButton(withTitle: button).hasDestructiveAction = destructive
        alert.addButton(withTitle: "Cancel")
        return present(alert) == .alertFirstButtonReturn
    }

    /// Lists what releasing will delete; true when the user chose Delete, shown in red when abandoning a run.
    static func confirmRelease(_ run: Run, plan: ReleasePlan) -> Bool {
        let alert = NSAlert()
        alert.messageText = plan.question
        alert.informativeText = "This deletes:\n" + plan.lines.joined(separator: "\n")
            + (plan.outcome.map { "\n\n" + $0 } ?? "")
        alert.addButton(withTitle: plan.confirmTitle).hasDestructiveAction = plan.abandoning
        alert.addButton(withTitle: "Cancel")
        return present(alert) == .alertFirstButtonReturn
    }

    /// Shows `alert` in front, on the night blue of the app's windows in dark: the system draws an alert on a
    /// grey glass of its own window, which the alert's window background does not reach.
    @discardableResult
    static func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let before = Set(NSApp.windows.map(\.windowNumber))
        NSApp.activate()
        // Runs once the alert is on screen, inside its modal loop: not on the main queue, which an alert
        // shown from a main-actor task keeps busy until the alert closes.
        RunLoop.main.perform(inModes: [.modalPanel]) {
            MainActor.assumeIsolated { tintGlass(ofWindowsNotIn: before) }
        }
        return alert.runModal()
    }

    private static func tintGlass(ofWindowsNotIn before: Set<Int>) {
        guard #available(macOS 26, *),
              NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        else { return }
        for window in NSApp.windows where !before.contains(window.windowNumber) {
            guard let frame = window.contentView?.superview ?? window.contentView else { continue }
            tintGlass(in: frame)
        }
    }

    @available(macOS 26, *)
    private static func tintGlass(in view: NSView) {
        if let glass = view as? NSGlassEffectView {
            glass.tintColor = Brand.windowBackground
        }
        view.subviews.forEach(tintGlass(in:))
    }
}
