import Foundation

/// The final report of a run, saved by `tp run-report` next to the run state, and what "Read the report"
/// opens: the saved report of a finished run, as a page in the browser when the run was tested in the app,
/// else in a window of the app; the session has its own entry in the card's menu ("Open the session").
public enum RunReport {
    public static func file(runID: String, runsDirectory: URL) -> URL {
        runsDirectory.appendingPathComponent("\(runID).report.md")
    }

    /// True to open the saved report rather than the session: a finished run whose report was saved.
    public static func opensFile(run: Run, reportSavedAt: Date?) -> Bool {
        run.status == .done && reportSavedAt != nil
    }

    /// The report as a web page with the screenshots of the test in the app, written by `tp run-report`
    /// when the run kept screenshots.
    public static func page(runID: String, runsDirectory: URL) -> URL {
        runsDirectory.appendingPathComponent("\(runID).report.html")
    }

    /// The page "Read the report" opens in the browser rather than the report window: written with the
    /// report saved last, never older (a report saved again without screenshots removes it).
    public static func opensPage(reportSavedAt: Date?, pageSavedAt: Date?) -> Bool {
        guard let reportSavedAt, let pageSavedAt else { return false }
        return pageSavedAt >= reportSavedAt
    }

    public static func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }
}
