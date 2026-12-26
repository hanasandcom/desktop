import SwiftUI

private struct ImageReviewVisibility: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var imageReviewVisible: Bool? {
        get { self[ImageReviewVisibility.self] }
        set { self[ImageReviewVisibility.self] = newValue }
    }
}

extension Hanasand {
    @CommandsBuilder var imageCommands: some Commands {
        ImageCommands(model: model)
    }
}

private struct ImageCommands: Commands {
    @ObservedObject var model: DesktopAgentModel
    @FocusedValue(\.imageReviewVisible) private var visible

    var body: some Commands {
        let locale = model.selectedLanguage.locale
        CommandMenu(locale.desktopText("Images")) {
            Button(locale.desktopText("Open Images")) {
                model.reviewingLocalImages = false
                model.selectedSection = .images
            }
            .keyboardShortcut("i", modifiers: [.command, .option])

            if !model.imageReviewItems.isEmpty {
                Button(locale.desktopText("Review images")) {
                    model.selectedSection = .images
                    model.reviewingLocalImages = true
                }
            }
            // File owns ⇧⌘I. Keep this menu entry available without another binding.
            Button(locale.desktopText("Import Images...")) {
                model.selectedSection = .images
                model.importImagesForReview()
            }

            if visible == true && !model.routeSearchPresented && model.hasHanasandAuth {
                Divider()
                Button(locale.desktopText("Keep Current")) {
                    model.decideCurrentImage(.keep)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(model.currentImageReviewItem == nil)

                Button(locale.desktopText("Discard Current")) {
                    model.decideCurrentImage(.discard)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(model.currentImageReviewItem == nil)

                Button(locale.desktopText("Undo Image Decision")) {
                    model.undoImageDecision()
                }
                .keyboardShortcut(
                    DesktopUndoShortcutRouting.commandShiftZTarget(section: model.selectedSection,
                                                                    dashboardPath: model.selectedDashboardPath) == .undoImageDecision
                        ? KeyboardShortcut("z", modifiers: [.command, .shift]) : nil
                )
                .disabled(model.imageReviewHistory.isEmpty)

                Button(locale.desktopText("Reveal Current Image")) {
                    model.revealCurrentImage()
                }
                .disabled(model.currentImageReviewItem == nil)

                Button(locale.desktopText("Trash Marked...")) {
                    model.requestTrashImagesApproval()
                    model.selectedSection = .control
                }
                .disabled(model.pendingApproval != nil || !model.hasDiscardedImages)
            }
        }
    }
}
