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

struct FeatureWorkspace<Content: View>: View {
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale
    let title: String
    let subtitle: String
    var contentMaxWidth: CGFloat = 1040
    var initialScrollTarget: String? = nil
    var fillsAvailableHeight = false
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
        VStack(spacing: 0) {
            TopBar()
            GeometryReader { viewport in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !title.isEmpty || !subtitle.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !title.isEmpty {
                                    Text(locale.desktopText(title))
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(theme.text)
                                }
                                if !subtitle.isEmpty {
                                    Text(locale.desktopText(subtitle))
                                        .font(.system(size: 13, weight: .regular))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(2)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        content
                            .frame(maxWidth: .infinity, maxHeight: fillsAvailableHeight ? .infinity : nil, alignment: .topLeading)
                    }
                    .frame(maxWidth: contentMaxWidth,
                           minHeight: fillsAvailableHeight ? max(0, viewport.size.height - 60) : nil,
                           alignment: .topLeading)
                    .padding(.horizontal, 28)
                    .padding(.top, 28)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(theme.background)
        #if DEBUG
        // The inventory arrives after the enclosing workspace has appeared.
        .onPreferenceChange(ReviewGridTarget.self) { target in
            if let target { DispatchQueue.main.async { proxy.scrollTo(target, anchor: .top) } }
        }
        #endif
        .onChange(of: initialScrollTarget, initial: true) { _, target in
            guard let target else { return }
            DispatchQueue.main.async { proxy.scrollTo(target, anchor: .top) }
        }
        }
    }
}

#if DEBUG
struct ReviewGridTarget: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = nextValue() ?? value
    }
}
#endif
