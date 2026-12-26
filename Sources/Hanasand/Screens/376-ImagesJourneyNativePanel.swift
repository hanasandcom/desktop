import SwiftUI

struct ImagesJourneyNativePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme

    var body: some View {
        if model.reviewingLocalImages {
            ImageReviewWorkspace()
        } else {
        VStack(spacing: 0) {
            TopBar()
            GalleryLibraryNativePanel()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.background)
        }
    }
}
