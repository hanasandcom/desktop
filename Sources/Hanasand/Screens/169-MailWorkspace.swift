import SwiftUI

struct MailWorkspace: View {
    @Environment(\.desktopTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            MailNativePanel()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
        .background(theme.background)
    }
}
