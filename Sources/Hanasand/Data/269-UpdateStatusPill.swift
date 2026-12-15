import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct UpdateStatusPill: View {
    @Environment(\.desktopTheme) var theme

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(theme.accent)
                .frame(width: 7, height: 7)
            Text("Update available")
                .lineLimit(1)
        }
        .font(.system(size: 11, weight: .bold))
        .frame(height: 28)
        .padding(.horizontal, 10)
        .background(theme.cardRaised)
        .overlay(Capsule().stroke(theme.divider, lineWidth: 1))
        .clipShape(Capsule())
    }

}
