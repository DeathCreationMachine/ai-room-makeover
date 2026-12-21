import SwiftUI
import UIKit

/// User-selectable appearance, persisted via @AppStorage("appearance").
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Warm, quiet interior palette. One accent (clay), tinted neutrals,
/// no gradients or glows — the room photography carries the color.
/// Colors are adaptive: the light values are the original palette,
/// dark values are warm charcoal equivalents so text stays readable.
enum Theme {
    private static func adaptive(
        light: (Double, Double, Double),
        dark: (Double, Double, Double),
        lightAlpha: Double = 1, darkAlpha: Double = 1
    ) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: darkAlpha)
                : UIColor(red: light.0, green: light.1, blue: light.2, alpha: lightAlpha)
        })
    }

    static let background = adaptive(light: (0.973, 0.957, 0.929),   // warm cream
                                     dark: (0.086, 0.078, 0.071))    // warm charcoal
    static let surface = adaptive(light: (1.0, 0.992, 0.976),
                                  dark: (0.141, 0.125, 0.110))
    static let surfaceMuted = adaptive(light: (0.937, 0.910, 0.859), // beige
                                       dark: (0.204, 0.176, 0.145))
    static let ink = adaptive(light: (0.161, 0.141, 0.122),
                              dark: (0.961, 0.933, 0.882))
    static let secondary = adaptive(light: (0.435, 0.396, 0.353),
                                    dark: (0.780, 0.729, 0.671))
    static let muted = adaptive(light: (0.612, 0.573, 0.525),
                                dark: (0.604, 0.553, 0.494))
    static let accent = adaptive(light: (0.596, 0.357, 0.247),      // clay
                                 dark: (0.722, 0.447, 0.322))
    /// Accent used as text: darker on cream, lighter on charcoal.
    static let accentDark = adaptive(light: (0.475, 0.271, 0.184),
                                     dark: (0.882, 0.647, 0.502))
    static let line = adaptive(light: (0.161, 0.141, 0.122),
                               dark: (0.961, 0.933, 0.882),
                               lightAlpha: 0.10, darkAlpha: 0.14)
    static let success = adaptive(light: (0.298, 0.486, 0.357),
                                  dark: (0.478, 0.710, 0.541))
    static let danger = adaptive(light: (0.698, 0.263, 0.212),
                                 dark: (0.910, 0.518, 0.447))

    static let pagePadding: CGFloat = 20
    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
}

extension Font {
    /// Serif display for headings, system sans for interface text.
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var enabled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(enabled ? Theme.accent : Theme.muted)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Theme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
