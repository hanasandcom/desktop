import SwiftUI

enum AppearancePreference: String, CaseIterable, Identifiable {
    case obsidian, graphite, light

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .obsidian: "moon.fill"
        case .graphite: "circle.lefthalf.filled"
        case .light: "sun.max"
        }
    }
    var preferredColorScheme: ColorScheme { self == .light ? .light : .dark }

    static func migrate(_ saved: String?, systemIsLight: Bool) -> Self {
        if saved == "system" { return systemIsLight ? .light : .obsidian }
        return Self(rawValue: saved ?? "") ?? .obsidian
    }
}
