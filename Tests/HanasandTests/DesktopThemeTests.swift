import XCTest
import SwiftUI
@testable import Hanasand

final class DesktopThemeTests: XCTestCase {
    func testSavedAppearanceMigration() {
        XCTAssertEqual(AppearancePreference.allCases.map(\.title), ["Obsidian", "Graphite", "Light"])
        XCTAssertEqual(AppearancePreference.migrate("dark", systemIsLight: true), .obsidian)
        XCTAssertEqual(AppearancePreference.migrate("system", systemIsLight: true), .light)
        XCTAssertEqual(AppearancePreference.migrate("system", systemIsLight: false), .obsidian)
        XCTAssertEqual(AppearancePreference.migrate(nil, systemIsLight: true), .obsidian)
        for option in AppearancePreference.allCases {
            XCTAssertEqual(AppearancePreference.migrate(option.rawValue, systemIsLight: false), option)
        }
    }

    func testSharedPaletteAndPointer() {
        for (option, background, edge) in [(AppearancePreference.obsidian, 0x0b0c0b, 0xfffaf0),
                                            (.graphite, 0x101112, 0xf3f5f8), (.light, 0xe3e5e7, 0x24262a)] {
            let palette = DesktopTheme(preference: option, systemScheme: .light)
            XCTAssertEqual(palette.isLight, option == .light)
            for (color, expected) in [(palette.background, background), (palette.cursorEdge, edge), (palette.accent, 0xe25b61)] {
                XCTAssertEqual(color, Color(.sRGB, red: Double(expected >> 16) / 255,
                                            green: Double((expected >> 8) & 255) / 255, blue: Double(expected & 255) / 255))
            }
        }
    }
}
