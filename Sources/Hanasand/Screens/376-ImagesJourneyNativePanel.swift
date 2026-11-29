import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ImagesJourneyNativePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @State private var section: Section = .library
    private let libraryMode: ImagesJourneyLibraryMode

    init(initialSection: String? = nil) {
        let requested: Section
        switch initialSection {
        case "galleryAlbums": requested = .albums
        case "gallery": requested = .library
        default: requested = Section(rawValue: initialSection ?? "") ?? .library
        }
        _section = State(initialValue: requested)
        self.libraryMode = ImagesJourneyLibraryMode(nativeSection: initialSection)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Section.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 12, weight: section == item ? .semibold : .medium))
                            .foregroundStyle(section == item ? theme.accent : theme.text)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .padding(.horizontal, 8)
                            .background(section == item ? theme.accentSoft : theme.cardRaised,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(section == item ? theme.accent.opacity(0.3) : theme.divider.opacity(0.6), lineWidth: 1))
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            switch section {
            case .library: GalleryLibraryNativePanel(imagesOnly: libraryMode.mediaFilterIsImageOnly)
            case .albums: GalleryAlbumsNativePanel(embedded: true)
            case .upload: GalleryPhotoUploadNativePanel(onLibrary: { section = .library })
            case .deviceReview: DevicePhotoReviewNativePanel(loadsPhotoLibrary: !model.isVisualFixture)
            case .fileReview: ImageReviewWorkspace(embedded: true)
            }
        }
    }

    private enum Section: String, CaseIterable, Identifiable {
        case library, albums, upload, deviceReview, fileReview
        var id: String { rawValue }
        var title: String {
            switch self {
            case .library: "Library"
            case .albums: "Albums"
            case .upload: "Upload"
            case .deviceReview: "Device photos"
            case .fileReview: "File review"
            }
        }
    }
}

enum ImagesJourneyLibraryMode: Equatable {
    case images
    case allMedia

    init(nativeSection: String?) {
        self = ["gallery", "galleryAlbums"].contains(nativeSection ?? "") ? .allMedia : .images
    }

    var mediaFilterIsImageOnly: Bool { self == .images }
}

private struct GalleryPhotoUploadNativePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @State private var selection: [PhotosPickerItem] = []
    @State private var uploadPending = false
    @State private var stopRequested = false
    @State private var completed = 0
    @State private var progress = ""
    @State private var error = ""
    var onLibrary: () -> Void

    private var sessionFingerprint: String {
        let value = model.settings
        return "\(value.cdnBaseURL)|\(value.userID)|\(value.authToken.hashValue)|\(value.impersonatingUserID)|\(value.impersonationToken.hashValue)"
    }

    private var impersonating: Bool {
        !model.settings.impersonatingUserID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !model.settings.impersonationToken.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.hasHanasandAuth {
                NativeEmptyState(title: "Sign in to upload photos", message: "Photos are added to the private image library for your signed-in account.")
            } else if impersonating {
                NativeEmptyState(title: "Return to your own account", message: "Photo uploads are unavailable while an impersonation token or target account is active.")
            } else {
                NativeGroupPanel(title: "Choose photos", subtitle: "The upload is checked against your CDN account before photo data is sent") {
                    PhotosPicker(selection: $selection, maxSelectionCount: 50, matching: .images) {
                        Label(selection.isEmpty ? "Choose photos" : "Change selection · \(selection.count) selected", systemImage: "photo.on.rectangle.angled")
                    }
                    .buttonStyle(.bordered)
                    .disabled(uploadPending)

                    if !selection.isEmpty {
                        Text("\(selection.count) selected · Up to 50 MB per photo")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        ActionButton(title: uploadPending ? "Uploading…" : "Upload selected", icon: "arrow.up.to.line", tone: .normal) {
                            Task { await uploadSelection() }
                        }
                        .disabled(uploadPending || selection.isEmpty)
                        if uploadPending {
                            ActionButton(title: stopRequested ? "Stopping…" : "Stop after current", icon: "stop.fill") {
                                stopRequested = true
                            }
                            .disabled(stopRequested)
                        } else {
                            ActionButton(title: "Clear selection", icon: "xmark") { selection = []; error = "" }
                                .disabled(selection.isEmpty)
                        }
                    }
                    if completed > 0 {
                        Text("\(completed) photo\(completed == 1 ? "" : "s") added to your library.")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textSecondary)
                        ActionButton(title: "View library", icon: "photo.stack", tone: .normal, action: onLibrary)
                    }
                    if !progress.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(progress).font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(progress)
                    }
                    if !error.isEmpty {
                        Text(error).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.danger).textSelection(.enabled)
                        if !selection.isEmpty && !uploadPending {
                            ActionButton(title: "Retry remaining photos", icon: "arrow.clockwise", tone: .normal) {
                                Task { await uploadSelection() }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: sessionFingerprint) { _, _ in
            if uploadPending { stopRequested = true }
        }
    }

    @MainActor private func uploadSelection() async {
        guard !uploadPending, !selection.isEmpty, !impersonating, model.hasHanasandAuth else { return }
        uploadPending = true
        stopRequested = false
        error = ""
        let selected = selection
        let snapshot = model.settings
        let client: GalleryPhotoUploadClient
        do { client = try GalleryPhotoUploadClient(settings: snapshot) }
        catch {
            self.error = error.localizedDescription
            uploadPending = false
            return
        }

        var uploadIndex = 0
        let result = await GalleryPhotoUploadQueue.run(selected, shouldStop: { stopRequested }) { item in
            let index = uploadIndex
            progress = "Preparing photo \(index + 1) of \(selected.count)…"
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw GalleryPhotoUploadError.invalidSize
            }
            let mime = item.supportedContentTypes.compactMap(\.preferredMIMEType).first?.lowercased() ?? ""
            guard let ext = Self.fileExtension(for: mime) else { throw GalleryPhotoUploadError.unsupportedType }
            let photo = GalleryPhotoUpload(name: "Photo-\(UUID().uuidString).\(ext)", type: mime, data: data)
            progress = "Uploading photo \(index + 1) of \(selected.count)…"
            _ = try await client.upload(photo)
            uploadIndex += 1
        }

        completed += result.completedCount
        selection = result.pending
        progress = ""
        uploadPending = false
        stopRequested = false
        if let issue = result.error { error = "\(issue) The remaining selection is ready to retry." }
        else if result.stopped { error = "Stopped after the current photo. The remaining selection is ready to upload." }
        else if result.completedCount > 0 { error = "" }
    }

    private static func fileExtension(for mime: String) -> String? {
        switch mime {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/gif": "gif"
        case "image/webp": "webp"
        case "image/avif": "avif"
        case "image/heic": "heic"
        case "image/heif": "heif"
        default: nil
        }
    }
}
