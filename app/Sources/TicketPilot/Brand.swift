import AppKit
import SwiftUI

/// The app icon's orange and night blue (`AppIcon.svg`). No alarm colours.
enum Brand {
    static let orange = Color(red: 0xF2 / 255, green: 0xA9 / 255, blue: 0x3B / 255)
    /// Orange text on an orange-tinted background, at least 4.5:1 in light and dark.
    static let orangeText = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark
            ? NSColor(red: 0xF5 / 255, green: 0xBE / 255, blue: 0x68 / 255, alpha: 1)
            : NSColor(red: 0x7A / 255, green: 0x4A / 255, blue: 0x00 / 255, alpha: 1)
    })
    static let tint = orange.opacity(0.18)
    static let nightText = Color(red: 0xDD / 255, green: 0xE3 / 255, blue: 0xEE / 255)
    /// Secondary text on the night blue: about 6:1 on the background, 5:1 on a card.
    static let nightSecondaryText = Color(red: 0x9A / 255, green: 0xA3 / 255, blue: 0xB6 / 255)
    /// Tertiary text on the night blue, for details that are not needed.
    static let nightTertiaryText = Color(red: 0x74 / 255, green: 0x80 / 255, blue: 0xA0 / 255)
    /// The setup card on the night blue: opaque and neutral, so that its orange outline stays warm.
    static let setupCard = Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x3A / 255)
    /// The windows' background: the icon's night blue in dark, a little less saturated than `night` for a large
    /// surface; the system's in light.
    static let windowBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0x16 / 255, green: 0x1F / 255, blue: 0x38 / 255, alpha: 1)
            : NSColor.windowBackgroundColor
    }
    /// The icon's night blue, top to bottom (`AppIcon.svg`): the panel's backdrop in dark.
    /// The popover's backdrop in dark: a little lighter than the panel it opens from, so that it stands out.
    static let nightRaised = LinearGradient(
        colors: [
            Color(red: 0x24 / 255, green: 0x34 / 255, blue: 0x5E / 255),
            Color(red: 0x16 / 255, green: 0x21 / 255, blue: 0x3F / 255),
        ],
        startPoint: .top,
        endPoint: .bottom
    )
    static let night = LinearGradient(
        colors: [
            Color(red: 0x1D / 255, green: 0x2B / 255, blue: 0x4F / 255),
            Color(red: 0x0E / 255, green: 0x17 / 255, blue: 0x30 / 255),
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// The panel's buttons: the primary one a compact orange-tinted pill on the neutral background, the
/// secondary one a smaller, outlined pill that lights up under the pointer.
struct BrandButtonStyle: ButtonStyle {
    enum Kind {
        case primary, secondary
    }

    var kind: Kind = .primary

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        switch kind {
        case .primary:
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(Brand.orangeText)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Brand.tint, in: Capsule())
                .overlay(Capsule().strokeBorder(Brand.orange.opacity(0.35), lineWidth: 1))
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
                .contentShape(Capsule())
        case .secondary:
            SecondaryButtonBody(configuration: configuration, isEnabled: isEnabled)
        }
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brand: BrandButtonStyle { BrandButtonStyle() }
    static var brandSecondary: BrandButtonStyle { BrandButtonStyle(kind: .secondary) }
}

/// The secondary button: outlined so it reads as a button, highlighted with the pointing hand on hover.
private struct SecondaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isEnabled: Bool

    @State private var hovering = false
    /// The pointing hand is pushed once and always popped, even if the panel closes under the pointer.
    @State private var pushedCursor = false

    var body: some View {
        configuration.label
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(hovering && isEnabled ? 0.1 : 0.04), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Capsule())
            .onHover { inside in
                hovering = inside
                setPointingHand(inside && isEnabled)
            }
            .onDisappear { setPointingHand(false) }
    }

    private func setPointingHand(_ on: Bool) {
        guard on != pushedCursor else { return }
        if on { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        pushedCursor = on
    }
}

/// The text on the night blue: an off-white with a touch of blue, softer than pure white (about 12:1),
/// its secondary and tertiary levels readable on a card, and the controls (switches) in the icon's orange
/// rather than the system blue, which clashes with the night blue. In light, the system's.
private struct NightText: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let dark = colorScheme == .dark
        // One view whatever the scheme: switching the appearance keeps the panel's and windows' state.
        return content
            .foregroundStyle(
                dark ? AnyShapeStyle(Brand.nightText) : AnyShapeStyle(.primary),
                dark ? AnyShapeStyle(Brand.nightSecondaryText) : AnyShapeStyle(.secondary),
                dark ? AnyShapeStyle(Brand.nightTertiaryText) : AnyShapeStyle(.tertiary)
            )
            .tint(dark ? Brand.orange : nil)
    }
}

/// A popover on a raised night blue in dark, to stand out from the panel it opens from; the system's in light.
private struct NightPresentation: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if colorScheme == .dark {
            content.presentationBackground(Brand.nightRaised)
        } else {
            content
        }
    }
}

extension View {
    /// The panel's and the windows' text: off-white in dark, the system's in light.
    func nightText() -> some View {
        modifier(NightText())
    }

    func nightPresentation() -> some View {
        modifier(NightPresentation())
    }
}
