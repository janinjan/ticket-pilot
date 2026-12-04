import SwiftUI
import TicketPilotCore

/// The steps window: what each of the ten steps does, and the two settings that turn a part on or off.
struct StepsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(StepCatalog.steps) { step in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(step.number). \(step.title)")
                            .font(.callout.weight(.semibold))
                        Text(step.sentence)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let setting = step.setting {
                            Toggle(Self.toggleTitle(setting), isOn: binding(setting))
                                .disabled(model.configError != nil)
                                .accessibilityHint(model.configError == nil ? "" : "Fix the config first, see Diagnostics")
                        }
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                Text("The settings apply to the next runs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // The window's background shows: the night blue in dark (`ClosableWindow`).
        .scrollContentBackground(.hidden)
        .frame(width: 460)
    }

    private static func toggleTitle(_ setting: ConfigEditor.WorkflowFlag) -> String {
        switch setting {
        case .comparePlatforms: "Compare with the other platforms"
        case .testInApp: "Offer the test in the app"
        }
    }

    private func binding(_ setting: ConfigEditor.WorkflowFlag) -> Binding<Bool> {
        switch setting {
        case .comparePlatforms: $model.comparesPlatforms
        case .testInApp: $model.testsInApp
        }
    }
}
