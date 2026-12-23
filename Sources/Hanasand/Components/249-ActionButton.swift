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

struct ActionButton: View {
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale
    let title: String
    let icon: String
    var tone: ActionTone = .normal
    var expands: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                Text(locale.desktopText(title))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .allowsTightening(true)
            }
            .frame(maxWidth: expands ? .infinity : nil, alignment: expands ? .leading : .center)
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(tone == .danger ? theme.danger : theme.text)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(tone == .danger ? theme.danger.opacity(0.12) : theme.cardRaised)
            .overlay(
                Capsule()
                    .stroke(tone == .danger ? theme.danger.opacity(0.28) : theme.divider.opacity(0.8), lineWidth: 1)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
