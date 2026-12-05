import Foundation

/// The plugin's ten steps as the steps window describes them: the title of `RunLine.stepLabel`, one
/// sentence, and the workflow setting that turns the step's optional part on or off.
public struct StepDescription: Sendable, Identifiable {
    public var number: Int
    public var name: String
    public var title: String
    public var sentence: String
    public var setting: ConfigEditor.WorkflowFlag?

    public var id: String { name }
}

public enum StepCatalog {
    public static let steps: [StepDescription] = RunLine.stepNames.enumerated().map { index, name in
        StepDescription(
            number: index + 1, name: name, title: RunLine.stepLabel(name), sentence: sentence(name),
            setting: setting(name)
        )
    }

    private static func sentence(_ name: String) -> String {
        switch name {
        case "understand": "Reads the ticket, its comments and every linked source, lists the numbered requests and waits for your go."
        case "prepare": "Syncs the repository and creates a worktree and a branch of its own."
        case "research": "Looks at the backend contract, the precedents and the architecture, and at the twin tickets and the code of the other platforms."
        case "compare": "Compares the sources in a table and asks one question per real divergence."
        case "implement": "Writes the change behind a feature toggle, with its tests."
        case "verify": "Builds, runs the tests and checks that the toggle OFF changes nothing."
        case "review": "A reviewer and an auditor read the whole change; what they confirm is fixed."
        case "commits": "Creates the commits, split by size, and verifies each one."
        case "report": "Writes the report and gives the command that sends the branch."
        case "app_test": "Asks you once the commits are ready; on a yes, launches the app on a simulator or emulator and runs the test plan."
        default: ""
        }
    }

    private static func setting(_ name: String) -> ConfigEditor.WorkflowFlag? {
        switch name {
        case "research": .comparePlatforms
        case "app_test": .testInApp
        default: nil
        }
    }
}
