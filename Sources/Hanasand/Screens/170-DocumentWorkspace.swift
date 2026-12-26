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

struct DocumentWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State var confirmClear = false
    @State var isDropTargeted = false

    var body: some View {
        FeatureWorkspace(title: "", subtitle: "", fillsAvailableHeight: model.documentPages.isEmpty) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    if !model.documentPages.isEmpty {
                        Label("\(model.documentPages.count)", systemImage: "doc.on.doc")
                            .help("Pages")
                    }
                    if !model.exportedDocumentPath.isEmpty {
                        Button(action: model.revealExportedDocument) {
                            Label(URL(fileURLWithPath: model.exportedDocumentPath).lastPathComponent,
                                  systemImage: "folder").lineLimit(1).truncationMode(.middle)
                        }
                        .help("Last export")
                    }
                    Spacer(minLength: 4)
                    Group {
                        Button("Import", systemImage: "square.and.arrow.down", action: model.importDocumentPages)
                            .help("Import")
                        if !model.documentPages.isEmpty {
                            Button("Export PDF", systemImage: "doc.richtext", action: model.exportDocumentPDF)
                                .help("Export PDF")
                        }
                        if model.documentPages.count > 1 {
                            Button("Clear", systemImage: "trash", role: .destructive) { confirmClear = true }
                                .help("Clear")
                        }
                    }
                    .labelStyle(.iconOnly)
                }
                if !model.documentStatus.isEmpty {
                    Text(LocalizedStringKey(model.documentStatus))
                        .font(.callout)
                        .foregroundStyle(theme.textSecondary)
                }
                if model.documentPages.isEmpty {
                    Label(isDropTargeted ? "Drop to import" : "Drop PDFs or images", systemImage: "doc.badge.plus")
                        .foregroundStyle(theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(Array(model.documentPages.enumerated()), id: \.element.id) { index, page in
                            VStack(alignment: .leading, spacing: 10) {
                                Image(nsImage: page.image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 220)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.black.opacity(0.18))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                HStack {
                                    Text("Page \(index + 1)")
                                        .font(.system(size: 12, weight: .black))
                                    Spacer()
                                    Text(page.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(theme.textTertiary)
                                        .lineLimit(1)
                                }
                                HStack(spacing: 8) {
                                    if model.documentPages.count > 1 {
                                        Button("Up") { model.moveDocumentPage(page, direction: -1) }
                                            .disabled(index == 0)
                                        Button("Down") { model.moveDocumentPage(page, direction: 1) }
                                            .disabled(index == model.documentPages.count - 1)
                                    }
                                    Button("Rotate") { model.rotateDocumentPage(page) }
                                    Spacer()
                                    Button("Delete") { model.removeDocumentPage(page) }
                                        .foregroundStyle(theme.danger)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .bold))
                            }
                            .padding(12)
                            .background(theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .contextMenu {
                                Button("Reveal Source") {
                                    model.revealDocumentPageSource(page)
                                }
                                .disabled(page.sourceURL == nil)
                                Button("Copy Title") {
                                    model.copyDocumentPageTitle(page)
                                }
                                Divider()
                                Button("Move Up") {
                                    model.moveDocumentPage(page, direction: -1)
                                }
                                .disabled(index == 0)
                                Button("Move Down") {
                                    model.moveDocumentPage(page, direction: 1)
                                }
                                .disabled(index == model.documentPages.count - 1)
                                Button("Rotate") {
                                    model.rotateDocumentPage(page)
                                }
                                Divider()
                                Button("Delete", role: .destructive) {
                                    model.removeDocumentPage(page)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
            model.importDocumentProviders(providers)
        }
        .alert("Clear document bundle?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { model.clearDocumentPages() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes \(model.documentPages.count) imported page\(model.documentPages.count == 1 ? "" : "s") from the local bundle. Original files are not deleted.")
        }
    }
}
