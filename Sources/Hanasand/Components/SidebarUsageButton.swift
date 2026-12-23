import SwiftUI

struct SidebarUsageButton: View {
    @Environment(\.desktopTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var presented = false

    static let betaMessage = "Usage is unlimited during Beta testing."

    var body: some View {
        let message = locale.desktopText(Self.betaMessage)
        Button { presented.toggle() } label: {
            Circle()
                .stroke(lineWidth: 2)
                .frame(width: 21, height: 21)
                .overlay {
                    Image(systemName: "infinity")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(theme.textSecondary)
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(message)
        .accessibilityLabel("AI usage")
        .accessibilityValue(Text(verbatim: message))
        .popover(isPresented: $presented, arrowEdge: .top) {
            Text(verbatim: message)
                .font(.system(size: 13))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280, alignment: .leading)
                .padding(16)
                .background(theme.cardRaised)
        }
    }
}
