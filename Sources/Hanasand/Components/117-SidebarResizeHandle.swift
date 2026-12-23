import AppKit
import SwiftUI

enum SidebarLayout: CaseIterable {
    case main, images

    var storageKey: String {
        switch self {
        case .main: "hanasand.desktop.sidebarWidth"
        case .images: "hanasand.desktop.imagesSidebarWidth"
        }
    }

    var defaultWidth: Double { self == .main ? 260 : 220 }

    func width(from saved: Double, translation: Double) -> Double {
        let limits: ClosedRange<Double> = self == .main ? 210...380 : 170...320
        let start = min(max(saved, limits.lowerBound), limits.upperBound)
        return min(max(start + translation, limits.lowerBound), limits.upperBound)
    }
}

struct ResizableSidebar: ViewModifier {
    @Environment(\.desktopTheme) private var theme
    @AppStorage private var savedWidth: Double
    @GestureState private var translation: Double = 0
    @State private var hovered = false
    private let layout: SidebarLayout
    private let collapsed: Bool

    init(_ layout: SidebarLayout, collapsed: Bool = false) {
        self.layout = layout
        self.collapsed = collapsed
        _savedWidth = AppStorage(wrappedValue: layout.defaultWidth, layout.storageKey)
    }

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content.frame(width: collapsed ? 68 : layout.width(from: savedWidth, translation: translation))
            if !collapsed {
                Rectangle()
                    .fill(hovered || translation != 0 ? theme.accent : theme.divider)
                    .frame(width: 1)
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    // The handle moves during a drag. Measure in the window and persist only on release.
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .updating($translation) { value, offset, transaction in
                                transaction.disablesAnimations = true
                                offset = value.translation.width
                            }
                            .onEnded { value in
                                savedWidth = layout.width(from: savedWidth, translation: value.translation.width)
                            }
                    )
                    .onHover { setHover($0) }
                    .onDisappear { setHover(false) }
                    .help("Drag to resize sidebar")
            }
        }
    }

    private func setHover(_ active: Bool) {
        guard hovered != active else { return }
        hovered = active
        if active {
            NSCursor.resizeLeftRight.push()
        } else {
            NSCursor.pop()
        }
    }
}
