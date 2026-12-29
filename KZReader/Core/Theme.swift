import SwiftUI
import UIKit

extension Color {
    init(hex: UInt64, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    var uiColorLuminance: Double {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
    }
}

struct KZColorScheme {
    let isDark: Bool
    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let onPrimaryContainer: Color
    let secondary: Color
    let onSecondary: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color
    let background: Color
    let onBackground: Color
    let surface: Color
    let onSurface: Color
    let surfaceVariant: Color
    let onSurfaceVariant: Color
    let surfaceContainerLow: Color
    let surfaceContainer: Color
    let surfaceContainerHigh: Color
    let outline: Color
    let outlineVariant: Color
    let error: Color

    static let rankGold = Color(hex: 0xF59E0B)
    static let rankSilver = Color(hex: 0x94A3B8)
    static let rankBronze = Color(hex: 0xD97757)
    static let successGreen = Color(hex: 0x10B981)

    static func resolve(palette: AccentPalette, customHue: Double, isDark: Bool) -> KZColorScheme {
        let accent = resolveAccentTokens(palette: palette, customHue: customHue, dark: isDark)
        if isDark {
            return KZColorScheme(
                isDark: true,
                primary: accent.primary,
                onPrimary: accent.onPrimary,
                primaryContainer: accent.primaryContainer,
                onPrimaryContainer: accent.onPrimaryContainer,
                secondary: accent.secondary,
                onSecondary: accent.onSecondary,
                secondaryContainer: accent.secondaryContainer,
                onSecondaryContainer: accent.onSecondaryContainer,
                background: Color(hex: 0x0E0F13),
                onBackground: Color(hex: 0xF4F4F6),
                surface: Color(hex: 0x15171E),
                onSurface: Color(hex: 0xF4F4F6),
                surfaceVariant: Color(hex: 0x21242E),
                onSurfaceVariant: Color(hex: 0xA1A6B4),
                surfaceContainerLow: Color(hex: 0x14161D),
                surfaceContainer: Color(hex: 0x1B1E27),
                surfaceContainerHigh: Color(hex: 0x232733),
                outline: Color(hex: 0x383C4A),
                outlineVariant: Color(hex: 0x262934),
                error: Color(hex: 0xF87171)
            )
        } else {
            return KZColorScheme(
                isDark: false,
                primary: accent.primary,
                onPrimary: accent.onPrimary,
                primaryContainer: accent.primaryContainer,
                onPrimaryContainer: accent.onPrimaryContainer,
                secondary: accent.secondary,
                onSecondary: accent.onSecondary,
                secondaryContainer: accent.secondaryContainer,
                onSecondaryContainer: accent.onSecondaryContainer,
                background: Color(hex: 0xFAF9F6),
                onBackground: Color(hex: 0x18181B),
                surface: Color(hex: 0xFFFFFF),
                onSurface: Color(hex: 0x18181B),
                surfaceVariant: Color(hex: 0xF2EFE9),
                onSurfaceVariant: Color(hex: 0x5A5A63),
                surfaceContainerLow: Color(hex: 0xF6F4EE),
                surfaceContainer: Color(hex: 0xF1EEE7),
                surfaceContainerHigh: Color(hex: 0xEAE6DD),
                outline: Color(hex: 0xDCD8CE),
                outlineVariant: Color(hex: 0xEAE6DD),
                error: Color(hex: 0xDC2626)
            )
        }
    }
}

struct AccentTokens {
    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let onPrimaryContainer: Color
    let secondary: Color
    let onSecondary: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color
}

func resolveAccentTokens(palette: AccentPalette, customHue: Double, dark: Bool) -> AccentTokens {
    switch palette {
    case .coral:
        return dark
            ? AccentTokens(primary: Color(hex: 0xFF6B4A), onPrimary: Color(hex: 0x3E0900), primaryContainer: Color(hex: 0x6B1E0D), onPrimaryContainer: Color(hex: 0xFFDAD2), secondary: Color(hex: 0xFBBF24), onSecondary: Color(hex: 0x3E2400), secondaryContainer: Color(hex: 0x5C3A04), onSecondaryContainer: Color(hex: 0xFEF3C7))
            : AccentTokens(primary: Color(hex: 0xE64A2E), onPrimary: .white, primaryContainer: Color(hex: 0xFFDAD2), onPrimaryContainer: Color(hex: 0x410B02), secondary: Color(hex: 0xD97706), onSecondary: .white, secondaryContainer: Color(hex: 0xFEF3C7), onSecondaryContainer: Color(hex: 0x451A03))
    case .indigo:
        return dark
            ? AccentTokens(primary: Color(hex: 0x818CF8), onPrimary: Color(hex: 0x16134B), primaryContainer: Color(hex: 0x2E2A72), onPrimaryContainer: Color(hex: 0xE0E7FF), secondary: Color(hex: 0x38BDF8), onSecondary: Color(hex: 0x062A3E), secondaryContainer: Color(hex: 0x0C4A6E), onSecondaryContainer: Color(hex: 0xE0F2FE))
            : AccentTokens(primary: Color(hex: 0x4F46E5), onPrimary: .white, primaryContainer: Color(hex: 0xE0E7FF), onPrimaryContainer: Color(hex: 0x1E1B4B), secondary: Color(hex: 0x0284C7), onSecondary: .white, secondaryContainer: Color(hex: 0xE0F2FE), onSecondaryContainer: Color(hex: 0x0C4A6E))
    case .emerald:
        return dark
            ? AccentTokens(primary: Color(hex: 0x34D399), onPrimary: Color(hex: 0x022C22), primaryContainer: Color(hex: 0x065F46), onPrimaryContainer: Color(hex: 0xD1FAE5), secondary: Color(hex: 0x2DD4BF), onSecondary: Color(hex: 0x042F2E), secondaryContainer: Color(hex: 0x115E59), onSecondaryContainer: Color(hex: 0xCCFBF1))
            : AccentTokens(primary: Color(hex: 0x059669), onPrimary: .white, primaryContainer: Color(hex: 0xD1FAE5), onPrimaryContainer: Color(hex: 0x064E3B), secondary: Color(hex: 0x0D9488), onSecondary: .white, secondaryContainer: Color(hex: 0xCCFBF1), onSecondaryContainer: Color(hex: 0x134E4A))
    case .rose:
        return dark
            ? AccentTokens(primary: Color(hex: 0xFB7185), onPrimary: Color(hex: 0x4C0519), primaryContainer: Color(hex: 0x881337), onPrimaryContainer: Color(hex: 0xFFE4E6), secondary: Color(hex: 0xF472B6), onSecondary: Color(hex: 0x500724), secondaryContainer: Color(hex: 0x831843), onSecondaryContainer: Color(hex: 0xFCE7F3))
            : AccentTokens(primary: Color(hex: 0xE11D48), onPrimary: .white, primaryContainer: Color(hex: 0xFFE4E6), onPrimaryContainer: Color(hex: 0x4C0519), secondary: Color(hex: 0xDB2777), onSecondary: .white, secondaryContainer: Color(hex: 0xFCE7F3), onSecondaryContainer: Color(hex: 0x500724))
    case .ocean:
        return dark
            ? AccentTokens(primary: Color(hex: 0x38BDF8), onPrimary: Color(hex: 0x062A3E), primaryContainer: Color(hex: 0x075985), onPrimaryContainer: Color(hex: 0xE0F2FE), secondary: Color(hex: 0x60A5FA), onSecondary: Color(hex: 0x10254B), secondaryContainer: Color(hex: 0x1E40AF), onSecondaryContainer: Color(hex: 0xDBEAFE))
            : AccentTokens(primary: Color(hex: 0x0284C7), onPrimary: .white, primaryContainer: Color(hex: 0xE0F2FE), onPrimaryContainer: Color(hex: 0x0C4A6E), secondary: Color(hex: 0x2563EB), onSecondary: .white, secondaryContainer: Color(hex: 0xDBEAFE), onSecondaryContainer: Color(hex: 0x1E3A8A))
    case .violet:
        return dark
            ? AccentTokens(primary: Color(hex: 0xA78BFA), onPrimary: Color(hex: 0x251256), primaryContainer: Color(hex: 0x4C1D95), onPrimaryContainer: Color(hex: 0xEDE9FE), secondary: Color(hex: 0xC084FC), onSecondary: Color(hex: 0x32104F), secondaryContainer: Color(hex: 0x581C87), onSecondaryContainer: Color(hex: 0xF3E8FF))
            : AccentTokens(primary: Color(hex: 0x7C3AED), onPrimary: .white, primaryContainer: Color(hex: 0xEDE9FE), onPrimaryContainer: Color(hex: 0x2E1065), secondary: Color(hex: 0x9333EA), onSecondary: .white, secondaryContainer: Color(hex: 0xF3E8FF), onSecondaryContainer: Color(hex: 0x3B0764))
    case .amber:
        return dark
            ? AccentTokens(primary: Color(hex: 0xFBBF24), onPrimary: Color(hex: 0x3D2200), primaryContainer: Color(hex: 0x78350F), onPrimaryContainer: Color(hex: 0xFEF3C7), secondary: Color(hex: 0xFB923C), onSecondary: Color(hex: 0x431407), secondaryContainer: Color(hex: 0x7C2D12), onSecondaryContainer: Color(hex: 0xFFEDD5))
            : AccentTokens(primary: Color(hex: 0xD97706), onPrimary: .white, primaryContainer: Color(hex: 0xFEF3C7), onPrimaryContainer: Color(hex: 0x451A03), secondary: Color(hex: 0xEA580C), onSecondary: .white, secondaryContainer: Color(hex: 0xFFEDD5), onSecondaryContainer: Color(hex: 0x431407))
    case .lime:
        return dark
            ? AccentTokens(primary: Color(hex: 0xA3E635), onPrimary: Color(hex: 0x1A2E05), primaryContainer: Color(hex: 0x365314), onPrimaryContainer: Color(hex: 0xECFCCB), secondary: Color(hex: 0x4ADE80), onSecondary: Color(hex: 0x052E16), secondaryContainer: Color(hex: 0x14532D), onSecondaryContainer: Color(hex: 0xDCFCE7))
            : AccentTokens(primary: Color(hex: 0x65A30D), onPrimary: .white, primaryContainer: Color(hex: 0xECFCCB), onPrimaryContainer: Color(hex: 0x1A2E05), secondary: Color(hex: 0x16A34A), onSecondary: .white, secondaryContainer: Color(hex: 0xDCFCE7), onSecondaryContainer: Color(hex: 0x052E16))
    case .custom:
        return generateCustomAccentTokens(rawHue: customHue, dark: dark)
    }
}

func hslToColor(hue: Double, saturation: Double, lightness: Double) -> Color {
    let h = ((hue.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
    let s = min(1, max(0, saturation))
    let l = min(1, max(0, lightness))
    let c = (1.0 - abs(2.0 * l - 1.0)) * s
    let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
    let m = l - c / 2.0
    let rgb: (Double, Double, Double)
    if h < 60 { rgb = (c, x, 0) }
    else if h < 120 { rgb = (x, c, 0) }
    else if h < 180 { rgb = (0, c, x) }
    else if h < 240 { rgb = (0, x, c) }
    else if h < 300 { rgb = (x, 0, c) }
    else { rgb = (c, 0, x) }
    return Color(.sRGB, red: min(1, max(0, rgb.0 + m)), green: min(1, max(0, rgb.1 + m)), blue: min(1, max(0, rgb.2 + m)), opacity: 1.0)
}

private func generateCustomAccentTokens(rawHue: Double, dark: Bool) -> AccentTokens {
    let hue = ((rawHue.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
    let secondaryHue = (hue + 28.0).truncatingRemainder(dividingBy: 360.0)
    if dark {
        let p = hslToColor(hue: hue, saturation: 0.88, lightness: 0.67)
        let s = hslToColor(hue: secondaryHue, saturation: 0.82, lightness: 0.70)
        return AccentTokens(
            primary: p,
            onPrimary: p.uiColorLuminance > 0.36 ? Color(hex: 0x141519) : .white,
            primaryContainer: hslToColor(hue: hue, saturation: 0.58, lightness: 0.25),
            onPrimaryContainer: hslToColor(hue: hue, saturation: 0.92, lightness: 0.92),
            secondary: s,
            onSecondary: s.uiColorLuminance > 0.36 ? Color(hex: 0x141519) : .white,
            secondaryContainer: hslToColor(hue: secondaryHue, saturation: 0.50, lightness: 0.24),
            onSecondaryContainer: hslToColor(hue: secondaryHue, saturation: 0.86, lightness: 0.92)
        )
    } else {
        let lightL = (hue >= 45 && hue <= 185) ? 0.40 : 0.47
        let p = hslToColor(hue: hue, saturation: 0.78, lightness: lightL)
        let s = hslToColor(hue: secondaryHue, saturation: 0.68, lightness: 0.44)
        return AccentTokens(
            primary: p,
            onPrimary: p.uiColorLuminance > 0.36 ? Color(hex: 0x141519) : .white,
            primaryContainer: hslToColor(hue: hue, saturation: 0.86, lightness: 0.91),
            onPrimaryContainer: hslToColor(hue: hue, saturation: 0.78, lightness: 0.20),
            secondary: s,
            onSecondary: s.uiColorLuminance > 0.36 ? Color(hex: 0x141519) : .white,
            secondaryContainer: hslToColor(hue: secondaryHue, saturation: 0.75, lightness: 0.92),
            onSecondaryContainer: hslToColor(hue: secondaryHue, saturation: 0.70, lightness: 0.20)
        )
    }
}

private struct KZThemeKey: EnvironmentKey {
    static let defaultValue = KZColorScheme.resolve(palette: .coral, customHue: 12, isDark: false)
}

extension EnvironmentValues {
    var kzTheme: KZColorScheme {
        get { self[KZThemeKey.self] }
        set { self[KZThemeKey.self] = newValue }
    }
}
