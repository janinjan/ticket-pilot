import Foundation
import Testing
@testable import TicketPilotCore

struct RunReportTests {
    static let saved = Date(timeIntervalSince1970: 1_000_000)

    /// "Read the report" shows the report, even while the session still runs or went on after it: the
    /// session has its own entry in the card's menu.
    @Test func finishedRunWithAReportOpensTheReport() {
        #expect(RunReport.opensFile(run: NeedsYouTrackerTests.run(status: .done), reportSavedAt: Self.saved))
    }

    @Test func noReportOpensTheSession() {
        #expect(!RunReport.opensFile(run: NeedsYouTrackerTests.run(status: .done), reportSavedAt: nil))
    }

    @Test func unfinishedRunOpensTheSession() {
        #expect(!RunReport.opensFile(run: NeedsYouTrackerTests.run(status: .waiting), reportSavedAt: Self.saved))
    }

    /// A run tested in the app opens its page, written with the last report; an older page is never shown.
    @Test func aPageWrittenWithTheLastReportOpens() {
        #expect(RunReport.opensPage(reportSavedAt: Self.saved, pageSavedAt: Self.saved))
        #expect(RunReport.opensPage(reportSavedAt: Self.saved, pageSavedAt: Self.saved.addingTimeInterval(1)))
        #expect(!RunReport.opensPage(reportSavedAt: Self.saved, pageSavedAt: Self.saved.addingTimeInterval(-60)))
        #expect(!RunReport.opensPage(reportSavedAt: Self.saved, pageSavedAt: nil))
        #expect(!RunReport.opensPage(reportSavedAt: nil, pageSavedAt: Self.saved))
        let runs = URL(fileURLWithPath: "/state/runs")
        #expect(RunReport.page(runID: "ABC-1--ios", runsDirectory: runs).path == "/state/runs/ABC-1--ios.report.html")
    }
}
