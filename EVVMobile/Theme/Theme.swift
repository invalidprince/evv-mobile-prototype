import SwiftUI

enum Theme {
    // MARK: Unity brand palette (2026-12-29 rebrand — locked)
    /// Electric blue #2D6BFF — gradient start.
    static let brandBlue = Color(red: 0x2D / 255, green: 0x6B / 255, blue: 0xFF / 255)
    /// Violet #7B2FF7 — gradient end.
    static let brandViolet = Color(red: 0x7B / 255, green: 0x2F / 255, blue: 0xF7 / 255)
    /// Dark navy #0A0E1E — brand background (login).
    static let brandNavy = Color(red: 0x0A / 255, green: 0x0E / 255, blue: 0x1E / 255)
    /// Pale lavender #C9C4FF — secondary text / accents on navy (11.7:1 on #0A0E1E).
    static let brandLavender = Color(red: 0xC9 / 255, green: 0xC4 / 255, blue: 0xFF / 255)
    /// Blue → violet primary gradient (fills only). White label: 4.51:1 at the
    /// blue end, 5.85:1 at the violet end — AA across the ramp.
    static let brandGradient = LinearGradient(colors: [brandBlue, brandViolet],
                                              startPoint: .leading, endPoint: .trailing)

    /// App tint / text-and-icon accent. Used mostly as a FOREGROUND color, so it
    /// is tuned for contrast rather than being the raw fill blue:
    ///   light #2259E6 (deeper brand blue) — 5.77:1 on white, 5.17:1 on
    ///         systemGroupedBackground, 4.89:1 on the #ECEAFF tint;
    ///   dark  #6B95FF (pale brand blue)  — 5.97:1 on #1C1C1E cards, 7.37:1 on black.
    /// Raw #2D6BFF would be only 4.04:1 on the grouped background / 3.77:1 on dark
    /// cards. Solid fills behind white labels use `brandBlue` / `brandGradient`.
    static let primary = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x6B / 255, green: 0x95 / 255, blue: 0xFF / 255, alpha: 1)
            : UIColor(red: 0x22 / 255, green: 0x59 / 255, blue: 0xE6 / 255, alpha: 1)
    })
    /// Pale blue/lavender tint for secondary-button fills and selected/pressed states.
    static let primaryTint = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x7B / 255, green: 0x2F / 255, blue: 0xF7 / 255, alpha: 0.22)
            : UIColor(red: 0xEC / 255, green: 0xEA / 255, blue: 0xFF / 255, alpha: 1)   // #ECEAFF
    })

    static let success = Color(red: 0.13, green: 0.69, blue: 0.30)
    static let warning = Color(red: 0.95, green: 0.72, blue: 0.10)
    static let danger  = Color(red: 0.86, green: 0.21, blue: 0.18)
    static let cardBackground = Color(UIColor.secondarySystemGroupedBackground)
    static let screenBackground = Color(UIColor.systemGroupedBackground)
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Theme.cardBackground)
            .cornerRadius(14)
            .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }
}

extension View {
    func cardStyle() -> some View { modifier(CardStyle()) }
}

struct PrimaryButtonStyle: ButtonStyle {
    // Fixed brand blue #2D6BFF fill (not the adaptive Theme.primary, whose dark
    // variant is too light for white text): white label 4.51:1 in both modes.
    var color: Color = Theme.brandBlue
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(enabled ? color : Color.gray.opacity(0.4))
            .cornerRadius(12)
            .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(Theme.primary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Theme.primaryTint)
            .cornerRadius(12)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 44

    private var initials: String {
        let parts = name.split(separator: " ")
        let first = parts.first?.first.map(String.init) ?? ""
        let last = parts.count > 1 ? parts.last?.first.map(String.init) ?? "" : ""
        return first + last
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(Theme.brandGradient)
            .clipShape(Circle())
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .cornerRadius(8)
    }
}
