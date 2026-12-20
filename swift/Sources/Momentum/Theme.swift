import SwiftUI

/// Values read straight out of the web app's stylesheet (public/styles.css) so
/// the native app and the web app are the same product, not two looks.
enum Theme {
    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB,
              red: Double((v >> 16) & 0xFF) / 255,
              green: Double((v >> 8) & 0xFF) / 255,
              blue: Double(v & 0xFF) / 255,
              opacity: 1)
    }

    // --bg / --bg-2
    static func bg(_ s: ColorScheme) -> Color { s == .dark ? hex(0x080B14) : hex(0xF2F5FB) }
    static func bg2(_ s: ColorScheme) -> Color { s == .dark ? hex(0x0D1220) : hex(0xE9EEF9) }
    // --card / --card-2
    static func card(_ s: ColorScheme) -> Color { s == .dark ? hex(0x131A2A) : hex(0xFFFFFF) }
    static func card2(_ s: ColorScheme) -> Color { s == .dark ? hex(0x0F1624) : hex(0xF7F9FE) }
    // --text / --text-2 / --muted / --line
    static func text(_ s: ColorScheme) -> Color { s == .dark ? hex(0xF2F6FF) : hex(0x0B1220) }
    static func text2(_ s: ColorScheme) -> Color { s == .dark ? hex(0xC6CFE4) : hex(0x3A4256) }
    static func muted(_ s: ColorScheme) -> Color { s == .dark ? hex(0x8B96AE) : hex(0x7A8397) }
    static func line(_ s: ColorScheme) -> Color { s == .dark ? hex(0x1F2940) : hex(0xE7ECF6) }
    // --accent / --accent-soft / --accent-2
    static func accent(_ s: ColorScheme) -> Color { s == .dark ? hex(0x4C7DFF) : hex(0x1F5BFF) }
    static func accentSoft(_ s: ColorScheme) -> Color { s == .dark ? hex(0x1A2440) : hex(0xE8EEFF) }
    static func accent2(_ s: ColorScheme) -> Color { s == .dark ? hex(0x9B7BFF) : hex(0x7C5CFF) }

    static let success = hex(0x12B981)
    static let warn = hex(0xFFB020)
    static let danger = hex(0xFF5C5C)

    // --r-xl / --r-lg / --r-md / --r-sm
    static let rXL: CGFloat = 28
    static let rLG: CGFloat = 22
    static let rMD: CGFloat = 16
    static let rSM: CGFloat = 12

    static let sidebarWidth: CGFloat = 256
}

/// --shadow: 0 10px 30px rgba(16,32,74,.08), 0 2px 6px rgba(16,32,74,.04)
struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = Theme.rXL
    var flat = false
    func body(content: Content) -> some View {
        content
            .background(Theme.card(scheme))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: scheme == .dark ? Color.black.opacity(0.45) : Theme.hex(0x10204A).opacity(0.08),
                    radius: 15, x: 0, y: 8)
            .shadow(color: scheme == .dark ? Color.black.opacity(0.25) : Theme.hex(0x10204A).opacity(0.04),
                    radius: 3, x: 0, y: 2)
            .opacity(flat ? 0.62 : 1)
    }
}

extension View {
    func card(radius: CGFloat = Theme.rXL, flat: Bool = false) -> some View {
        modifier(CardBackground(radius: radius, flat: flat))
    }
}
