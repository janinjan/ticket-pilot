import Foundation

/// The look of the panel and the windows, set in Settings: the system's, or always light or dark.
public enum AppAppearance: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    /// The UserDefaults key: an app preference, not a config setting, as the sound is.
    public static let defaultsKey = "Appearance"

    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// The saved choice; nothing saved, or a value this version does not know, is the system's.
    public static func saved(in defaults: UserDefaults) -> AppAppearance {
        guard let raw = defaults.string(forKey: defaultsKey) else { return .system }
        return AppAppearance(rawValue: raw) ?? .system
    }

    public func save(in defaults: UserDefaults) {
        defaults.set(self.rawValue, forKey: Self.defaultsKey)
    }
}
