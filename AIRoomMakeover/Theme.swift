import SwiftUI

/// Warm, quiet interior palette. One accent (clay), tinted neutrals,
/// no gradients or glows — the room photography carries the color.
enum Theme {
    static let background = Color(red: 0.973, green: 0.957, blue: 0.929) // warm cream
    static let surface = Color(red: 1.0, green: 0.992, blue: 0.976)
    static let surfaceMuted = Color(red: 0.937, green: 0.910, blue: 0.859) // beige
    static let ink = Color(red: 0.161, green: 0.141, blue: 0.122)
    static let secondary = Color(red: 0.435, green: 0.396, blue: 0.353)
    static let muted = Color(red: 0.612, green: 0.573, blue: 0.525)
    static let accent = Color(red: 0.596, green: 0.357, blue: 0.247) // clay
    static let accentDark = Color(red: 0.475, green: 0.271, blue: 0.184)
    static let line = Color(red: 0.161, green: 0.141, blue: 0.122).opacity(0.10)
    static let success = Color(red: 0.298, green: 0.486, blue: 0.357)
    static let danger = Color(red: 0.698, green: 0.263, blue: 0.212)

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
