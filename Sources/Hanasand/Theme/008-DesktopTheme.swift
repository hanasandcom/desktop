import SwiftUI

// Keep the palette in sync with app/src/theme/tokens.ts.
struct DesktopTheme {
    let isLight: Bool
    let background: Color
    let backgroundAlt: Color
    let backgroundRaised: Color
    let surface: Color
    let surfaceStrong: Color
    let surfaceBorder: Color
    let surfaceBorderSoft: Color
    let text: Color
    let textMuted: Color
    let textSoft: Color
    let accent: Color
    let accentSoft: Color
    let accentAlt: Color
    let success: Color
    let warning: Color
    let danger: Color
    let grid: Color
    let ambientPrimary: Color
    let ambientSecondary: Color
    let ambientNeutral: Color
    let shadow: Color
    let cursorStart: Color
    let cursorEnd: Color
    let cursorEdge: Color
    let cursorGlow: Color

    var backgroundElevated: Color { backgroundRaised }
    var sidebar: Color { backgroundAlt }
    var sidebarSelected: Color { surfaceStrong }
    var commandPanel: Color { backgroundAlt }
    var commandBar: Color { backgroundRaised }
    var card: Color { surface }
    var cardRaised: Color { surfaceStrong }
    var field: Color { backgroundRaised }
    var divider: Color { surfaceBorderSoft }
    var textSecondary: Color { textMuted }
    var textTertiary: Color { textSoft }
    var green: Color { success }

    init(preference: AppearancePreference, systemScheme _: ColorScheme) {
        isLight = preference == .light
        switch preference {
        case .obsidian:
            background = rgb(0x0b0c0b)
            backgroundAlt = rgb(0x121311)
            backgroundRaised = rgb(0x181917)
            surface = rgb(0x20211f)
            surfaceStrong = rgb(0x292a27)
            surfaceBorder = rgb(0x444640)
            surfaceBorderSoft = rgb(0x383a35)
            text = rgb(0xf1f3ee)
            textMuted = rgb(0xf1f3ee, 0.72)
            textSoft = rgb(0xf1f3ee, 0.46)
            accent = rgb(0xe25b61)
            accentSoft = rgb(0xf1f3ee, 0.06)
            accentAlt = rgb(0x74806e)
            success = rgb(0x87a37a)
            warning = rgb(0xc7b777)
            danger = rgb(0xd56b6f)
            grid = rgb(0xf1f3ee, 0.032)
            ambientPrimary = rgb(0x4f8469, 0.08)
            ambientSecondary = rgb(0xf1f3ee, 0.025)
            ambientNeutral = rgb(0xf1f3ee, 0.04)
            shadow = rgb(0x000000, 0.42)
            cursorStart = rgb(0x494947)
            cursorEnd = rgb(0x171719)
            cursorEdge = rgb(0xfffaf0)
            cursorGlow = rgb(0xffefce)
        case .graphite:
            background = rgb(0x101112)
            backgroundAlt = rgb(0x17181a)
            backgroundRaised = rgb(0x1f2023)
            surface = rgb(0x232528)
            surfaceStrong = rgb(0x2c2f33)
            surfaceBorder = rgb(0x45484e)
            surfaceBorderSoft = rgb(0x36393f)
            text = rgb(0xf3f5f8)
            textMuted = rgb(0xf3f5f8, 0.72)
            textSoft = rgb(0xf3f5f8, 0.46)
            accent = rgb(0xe25b61)
            accentSoft = rgb(0xf3f5f8, 0.06)
            accentAlt = rgb(0x8e9695)
            success = rgb(0x8ca88e)
            warning = rgb(0xc9bc80)
            danger = rgb(0xd56b6f)
            grid = rgb(0xf3f5f8, 0.032)
            ambientPrimary = rgb(0x7887aa, 0.08)
            ambientSecondary = rgb(0x9ba5b5, 0.06)
            ambientNeutral = rgb(0xf3f5f8, 0.04)
            shadow = rgb(0x000000, 0.42)
            cursorStart = rgb(0x505967)
            cursorEnd = rgb(0x171b23)
            cursorEdge = rgb(0xf3f5f8)
            cursorGlow = rgb(0xc7deff)
        case .light:
            background = rgb(0xe3e5e7)
            backgroundAlt = rgb(0xe9ebed)
            backgroundRaised = rgb(0xf0f1f2)
            surface = rgb(0xf5f5f4)
            surfaceStrong = rgb(0xe0e2e5)
            surfaceBorder = rgb(0xc5c8cc)
            surfaceBorderSoft = rgb(0xd5d7da)
            text = rgb(0x24262a)
            textMuted = rgb(0x24262a, 0.72)
            textSoft = rgb(0x24262a, 0.50)
            accent = rgb(0xe25b61)
            accentSoft = rgb(0x24262a, 0.055)
            accentAlt = rgb(0x56645d)
            success = rgb(0x38734a)
            warning = rgb(0x806b2f)
            danger = rgb(0xb53f45)
            grid = rgb(0x24262a, 0.035)
            ambientPrimary = rgb(0x5f7c68, 0.055)
            ambientSecondary = rgb(0x24262a, 0.025)
            ambientNeutral = rgb(0x24262a, 0.025)
            shadow = rgb(0x181b1e, 0.12)
            cursorStart = rgb(0xffffff)
            cursorEnd = rgb(0xe3e5e7)
            cursorEdge = rgb(0x24262a)
            cursorGlow = rgb(0xfff4d6)
        }
    }
}

private func rgb(_ hex: Int, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
          blue: Double(hex & 255) / 255, opacity: opacity)
}
