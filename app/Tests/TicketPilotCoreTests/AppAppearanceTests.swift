import Foundation
import Testing
@testable import TicketPilotCore

@Suite struct AppAppearanceTests {
    static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "tp-appearance-\(UUID().uuidString)"))
    }

    @Test func test_saved_withNothingSaved() throws {
        #expect(AppAppearance.saved(in: try Self.defaults()) == .system)
    }

    @Test func test_saved_withAChoiceSaved() throws {
        let defaults = try Self.defaults()
        AppAppearance.dark.save(in: defaults)
        #expect(AppAppearance.saved(in: defaults) == .dark)
        AppAppearance.light.save(in: defaults)
        #expect(AppAppearance.saved(in: defaults) == .light)
    }

    @Test func test_saved_withAnUnknownValue() throws {
        let defaults = try Self.defaults()
        defaults.set("sepia", forKey: AppAppearance.defaultsKey)
        #expect(AppAppearance.saved(in: defaults) == .system)
    }
}
