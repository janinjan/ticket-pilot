import Testing
@testable import TicketPilotCore

struct StepCatalogTests {
    @Test func test_everyStepHasASentenceInThePluginOrder() {
        #expect(StepCatalog.steps.map(\.name) == RunLine.stepNames)
        #expect(StepCatalog.steps.map(\.number) == Array(1...10))
        for step in StepCatalog.steps {
            #expect(!step.sentence.isEmpty, "\(step.name) has no sentence")
            #expect(step.title == RunLine.stepLabel(step.name))
        }
    }

    @Test func test_onlyTheResearchAndTheTestHaveASetting() {
        let settings = StepCatalog.steps.compactMap { step in step.setting.map { (step.name, $0) } }
        #expect(settings.map(\.0) == ["research", "app_test"])
        #expect(settings.map(\.1) == [.comparePlatforms, .testInApp])
    }
}
