import SwiftUI

struct ImagesJourneyNativePanel: View {
    @Environment(\.desktopTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            GalleryLibraryNativePanel()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.background)
    }
}
