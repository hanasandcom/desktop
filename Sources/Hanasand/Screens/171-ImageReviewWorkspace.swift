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

struct ImageReviewWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State var confirmTrash = false
    @State var isDropTargeted = false
    var embedded = false

    var discardCount: Int { model.imageReviewDecisions.values.filter { $0 == .discard }.count }
    var remaining: Int { max(model.imageReviewItems.count - model.imageReviewIndex, 0) }

    var body: some View {
        Group {
            if embedded {
                reviewContent
            } else {
                FeatureWorkspace(title: "", subtitle: "") {
                    reviewContent
                }
            }
        }
    }

    private var reviewContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button("Library", systemImage: "chevron.left") { model.reviewingLocalImages = false }
                Text("\(remaining)").monospacedDigit().help("Remaining")
                Label("\(model.imageReviewDecisions.values.filter { $0 == .keep }.count)", systemImage: "checkmark")
                    .help("Keep")
                Label("\(discardCount)", systemImage: "xmark").help("Discard later")
                Spacer()
                Group {
                    Button("Import images", systemImage: "photo.stack") { model.importImagesForReview() }.help("Import images")
                    Button("Undo", systemImage: "arrow.uturn.backward") { model.undoImageDecision() }
                        .disabled(model.imageReviewHistory.isEmpty).help("Undo")
                    Button("Restart", systemImage: "arrow.counterclockwise") { model.restartImageReview() }.help("Restart")
                    if discardCount > 0 {
                        Button("Trash marked", systemImage: "trash", role: .destructive) { confirmTrash = true }
                            .help("Trash marked")
                    }
                }.labelStyle(.iconOnly)
            }
            if !model.imageReviewStatus.isEmpty {
                Text(model.imageReviewStatus).font(.caption).foregroundStyle(theme.textSecondary)
            }
            if let current = model.currentImageReviewItem {
                NativeGroupPanel(title: current.title, subtitle: current.sizeLabel) {
                    Image(nsImage: current.image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 520)
                        .frame(maxWidth: .infinity)
                        .background(Color.black.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contextMenu {
                            Button("Keep") {
                                model.decideCurrentImage(.keep)
                            }
                            Button("Discard Later") {
                                model.decideCurrentImage(.discard)
                            }
                            Button("Undo Last Decision") {
                                model.undoImageDecision()
                            }
                            Divider()
                            Button("Reveal in Finder") {
                                model.revealCurrentImage()
                            }
                            Button("Copy Path") {
                                model.copyCurrentImagePath()
                            }
                        }
                    HStack(spacing: 10) {
                        ActionButton(title: "Discard later", icon: "xmark.circle", tone: .danger) { model.decideCurrentImage(.discard) }
                        ActionButton(title: "Keep", icon: "checkmark.circle") { model.decideCurrentImage(.keep) }
                        Spacer()
                        ActionButton(title: "Reveal", icon: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([current.url])
                        }
                    }
                }
            } else {
                NativeEmptyState(title: model.imageReviewItems.isEmpty ? (isDropTargeted ? "Drop to import" : "No images") : "Batch sorted", message: model.imageReviewItems.isEmpty ? "Drop images. Mark keep/discard; trash only when done." : "Review complete. Undo or trash marked files.")
            }
        }
        .focusedSceneValue(\.imageReviewVisible, true)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
            model.importImageProviders(providers)
        }
        .alert("Move marked images to Trash?", isPresented: $confirmTrash) {
            Button("Move to Trash", role: .destructive) { model.trashDiscardedImages() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(discardCount) image\(discardCount == 1 ? "" : "s") will be moved to the macOS Trash.")
        }
    }
}
