import AppKit
import SwiftUI

struct GalleryLibraryNativePanel: View {
    var onCreateAlbum: () -> Void = {}
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @State private var search = ""
    @State private var collection = "all"
    @State private var selectedMonth = ""
    @State private var albumTimeline: [GalleryAlbumMonth] = []
    @State private var albums: [GalleryAlbum] = []
    @State private var albumError = ""
    @State private var files: [GalleryLibraryItem] = []
    @State private var offset = 0
    @State private var hasMore = false
    @State private var loading = false
    @State private var loadingMore = false
    @State private var error = ""
    @State private var activeRequest = UUID()
    @State private var favoritePending: [String: UUID] = [:]
    @State private var restoring: Set<String> = []
    @State private var preview: GalleryLibraryItem?
    @State private var sessionRevision = 0

    private var impersonating: Bool {
        !model.settings.impersonatingUserID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !model.settings.impersonationToken.isEmpty
    }
    private var sessionIdentity: GalleryAlbumSessionIdentity {
        GalleryAlbumSessionIdentity(settings: model.settings)
    }
    private var selectedAlbumID: String? {
        guard collection.hasPrefix("album:") else { return nil }
        return String(collection.dropFirst("album:".count))
    }
    private var favoritesOnly: Bool { collection == "favorites" }
    private var imagesOnly: Bool { collection == "images" }
    private var videosOnly: Bool { collection == "videos" }
    private var recentOnly: Bool { collection == "recent" }
    private var trashOnly: Bool { collection == "trash" }
    private var groupedFiles: [(key: String, title: String, items: [GalleryLibraryItem])] {
        let grouped = Dictionary(grouping: files) { file -> String in
            guard let date = Self.libraryDate(for: file, recent: recentOnly) else { return "recent" }
            return String(Calendar.current.dateComponents([.year, .month], from: date).year ?? 0)
                + "-" + String(format: "%02d", Calendar.current.dateComponents([.year, .month], from: date).month ?? 0)
        }
        return grouped.keys.sorted(by: >).map { key in
            let items = (grouped[key] ?? []).sorted {
                (Self.libraryDate(for: $0, recent: recentOnly) ?? .distantPast) > (Self.libraryDate(for: $1, recent: recentOnly) ?? .distantPast)
            }
            let title: String
            if key == "recent" { title = "Recently added" }
            else if let date = items.first.flatMap({ Self.libraryDate(for: $0, recent: recentOnly) }) {
                title = date.formatted(.dateTime.month(.wide).year())
            } else { title = key }
            return (key, title, items)
        }
    }
    private var queryKey: GalleryLibraryQueryIdentity {
        GalleryLibraryQueryIdentity(
            search: search,
            collection: collection,
            month: selectedAlbumID == nil ? "" : selectedMonth,
            session: sessionIdentity
        )
    }
    private var emptyTitle: String {
        if selectedAlbumID != nil { return "No photos in this album" }
        if favoritesOnly { return "No favorites yet" }
        if videosOnly { return "No videos yet" }
        if imagesOnly { return "No images yet" }
        if trashOnly { return "Trash is empty" }
        return search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No photos yet" : "No matching photos"
    }
    private var emptyMessage: String {
        if selectedAlbumID != nil { return "This album has no photos matching your search." }
        if favoritesOnly { return "Mark files as favorites to find them here." }
        if trashOnly { return "Deleted files will appear here until they expire." }
        return search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Upload photos to start your private library."
            : "Try another search or choose a different collection."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.hasHanasandAuth {
                NativeEmptyState(title: "Sign in to view your files", message: "Your private file library uses the authenticated CDN session.")
            } else if impersonating {
                NativeEmptyState(title: "Return to your own account", message: "The private file library is unavailable while an impersonation token or target account is active.")
            } else {
                HStack(spacing: 0) {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 6) {
                            sectionLabel("LIBRARY")
                            collectionButton("All photos", value: "all", icon: "square.grid.2x2")
                            collectionButton("Recent", value: "recent", icon: "clock")
                            sectionLabel("COLLECTIONS")
                            collectionButton("Favorites", value: "favorites", icon: "heart")
                            collectionButton("Images", value: "images", icon: "photo")
                            collectionButton("Videos", value: "videos", icon: "video")
                            collectionButton("Trash", value: "trash", icon: "trash")
                            sectionLabel("ALBUMS")
                            ForEach(albums) { album in
                                collectionButton(album.name, value: "album:\(album.id)", icon: "rectangle.stack")
                            }
                            if albums.isEmpty && albumError.isEmpty {
                                Text("No albums yet").font(.system(size: 12)).foregroundStyle(theme.textTertiary)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                            }
                            Button(action: onCreateAlbum) {
                                Label("New album", systemImage: "plus")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                            if !albumError.isEmpty {
                                Text(albumError).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                                ActionButton(title: "Retry albums", icon: "arrow.clockwise") { Task { await loadAlbums() } }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(width: 220)
                    Rectangle().fill(theme.divider).frame(width: 1)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            Text(selectedAlbumID.flatMap { id in albums.first(where: { $0.id == id })?.name }
                                 ?? (trashOnly ? "Trash" : collection == "all" ? "Library" : collection.capitalized))
                                .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.text)
                            Spacer(minLength: 8)
                            TextField("Search photos", text: $search)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 380)
                                .accessibilityLabel("Search photos")
                            if selectedAlbumID != nil { monthPicker }
                            if !trashOnly {
                                ActionButton(title: "Upload", icon: "arrow.up.to.line") {
                                    model.openNativeDashboard(path: "/upload", label: "Upload")
                                }
                            }
                            ActionButton(title: loading ? "Loading…" : "Refresh", icon: "arrow.clockwise") {
                                retry()
                            }.disabled(loading || loadingMore)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 1) }

                        if !error.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Text(error).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.danger).textSelection(.enabled)
                                Spacer(minLength: 0)
                                ActionButton(title: "Retry", icon: "arrow.clockwise") { retry() }
                            }.padding(14)
                        }
                        ScrollView(.vertical) {
                            VStack(alignment: .leading, spacing: 14) {
                                if loading && files.isEmpty {
                                    NativeEmptyState(title: "Loading files", message: "Searching the signed-in account’s private CDN library.")
                                } else if files.isEmpty && error.isEmpty {
                                    NativeEmptyState(title: emptyTitle, message: emptyMessage)
                                } else {
                                    ForEach(groupedFiles, id: \.key) { group in
                                        VStack(alignment: .leading, spacing: 12) {
                                            Text(group.title)
                                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], alignment: .leading, spacing: 12) {
                                                ForEach(group.items) { file in
                                                    VStack(alignment: .leading, spacing: 6) {
                                                        libraryTile(file)
                                                        if trashOnly {
                                                            HStack {
                                                                Text(file.name ?? "Deleted file").font(.system(size: 11)).lineLimit(1)
                                                                Spacer(minLength: 4)
                                                                Button(restoring.contains(file.id) ? "Restoring…" : "Restore") {
                                                                    Task { await restore(file) }
                                                                }
                                                                .buttonStyle(.bordered)
                                                                .controlSize(.small)
                                                                .disabled(restoring.contains(file.id))
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.top, 8)
                                    }
                                    if hasMore {
                                        ActionButton(title: loadingMore ? "Loading more…" : "Load more", icon: "chevron.down") { loadMore() }
                                            .disabled(loading || loadingMore)
                                    }
                                }
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: sessionIdentity) { await loadAlbums() }
        .onChange(of: sessionIdentity) { _, _ in
            collection = "all"
            search = ""
            selectedMonth = ""
            albumTimeline = []
            preview = nil
        }
        .onChange(of: model.selectedNativeDashboardQuery["albumId"]) { _, requestedID in
            guard let requestedID, !requestedID.isEmpty else {
                if selectedAlbumID != nil { collection = "all" }
                return
            }
            selectRequestedAlbum(requestedID, from: albums)
        }
        .onChange(of: collection) { _, _ in
            selectedMonth = ""
            albumTimeline = []
        }
        .task(id: queryKey) {
            sessionRevision += 1
            let request = UUID()
            activeRequest = request
            files = []; offset = 0; hasMore = false; error = ""
            favoritePending = [:]
            preview = nil
            guard !impersonating, model.hasHanasandAuth else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            await loadPage(offset: 0, reset: true, request: request)
        }
        .onDisappear { activeRequest = UUID(); preview = nil }
        .overlay {
            if let item = preview {
                let currentFile = files.first(where: { $0.id == item.id }) ?? item
                ZStack {
                    Color.black.opacity(0.82).ignoresSafeArea()
                        .onTapGesture { preview = nil }
                    GalleryLibraryPreview(
                        settings: model.settings,
                        file: currentFile,
                        isFavorite: currentFile.isFavorite == true,
                        isSavingFavorite: favoritePending[currentFile.id] != nil,
                        onClose: { preview = nil },
                        onToggleFavorite: { await toggleFavorite(currentFile) }
                    )
                        .frame(maxWidth: 1_400, maxHeight: 1_000)
                        .padding(32)
                }
                .transition(.opacity)
                .zIndex(2)
            }
        }
    }

    private func collectionButton(_ title: String, value: String, icon: String) -> some View {
        Button {
            collection = value
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: collection == value ? .medium : .regular))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .foregroundStyle(collection == value ? theme.accent : theme.textSecondary)
                .background(collection == value ? theme.accentSoft : theme.cardRaised,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(loading || loadingMore)
        .accessibilityAddTraits(collection == value ? .isSelected : [])
    }

    @MainActor private func restore(_ file: GalleryLibraryItem) async {
        guard !restoring.contains(file.id) else { return }
        restoring.insert(file.id)
        defer { restoring.remove(file.id) }
        do {
            try await GalleryAlbumClient(settings: model.settings).restoreFromTrash(id: file.id)
            files.removeAll { $0.id == file.id }
            error = ""
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(theme.textTertiary)
            .padding(.top, 14)
            .padding(.bottom, 3)
    }

    private func libraryTile(_ file: GalleryLibraryItem) -> some View {
        Button {
            if file.type.hasPrefix("image/") || file.type.hasPrefix("video/") { preview = file }
            else { openFile(file) }
        } label: {
            Group {
                if file.type.hasPrefix("image/") {
                    GalleryLibraryThumbnail(settings: model.settings, file: file, sessionRevision: sessionRevision)
                } else {
                    ZStack {
                        theme.card
                        Image(systemName: file.type.hasPrefix("video/") ? "video" : "doc")
                            .font(.system(size: 34)).foregroundStyle(theme.textTertiary)
                    }
                }
            }
            .frame(height: 184)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(file.type.hasPrefix("image/") || file.type.hasPrefix("video/")
                            ? "Preview \(file.name ?? "media")"
                            : "Open \(file.name ?? "file")")
        .help(file.name ?? "Open media")
    }

    private var monthPicker: some View {
        Picker("Capture month", selection: $selectedMonth) {
            Text("All months").tag("")
            ForEach(albumTimeline) { month in
                Text("\(month.monthKey) · \(month.photoCount)").tag(month.monthKey)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(maxWidth: 220, alignment: .trailing)
        .disabled(loading || loadingMore || albumTimeline.isEmpty)
        .accessibilityLabel("Filter album by capture month")
    }

    private func openFile(_ file: GalleryLibraryItem) {
        model.openNativeDashboard(path: "/cdn/files", label: file.name ?? "CDN file", detailID: file.id)
    }

    private static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    private static func libraryDate(for file: GalleryLibraryItem, recent: Bool = false) -> Date? {
        if recent { return file.uploadedAt.flatMap(parseDate) }
        return file.photoTakenAt.flatMap(parseDate)
            ?? file.sourceModifiedAt.flatMap(parseDate)
            ?? file.uploadedAt.flatMap(parseDate)
    }

    @MainActor private func loadAlbums() async {
        let settings = model.settings
        let identity = sessionIdentity
        albums = []
        albumError = ""
        guard !impersonating, model.hasHanasandAuth else { return }
        do {
            let loaded = try await GalleryAlbumClient(settings: settings).listAlbums()
            guard identity == sessionIdentity else { return }
            albums = loaded
            if let requestedID = model.selectedNativeDashboardQuery["albumId"], !requestedID.isEmpty {
                selectRequestedAlbum(requestedID, from: loaded)
            }
        } catch {
            guard identity == sessionIdentity else { return }
            albumError = error.localizedDescription
        }
    }

    @MainActor private func selectRequestedAlbum(_ requestedID: String, from availableAlbums: [GalleryAlbum]) {
        guard availableAlbums.contains(where: { $0.id == requestedID }) else {
            albumError = "The requested album is not available to this account."
            return
        }
        albumError = ""
        search = ""
        selectedMonth = ""
        albumTimeline = []
        collection = "album:\(requestedID)"
    }

    @MainActor private func loadPage(offset requestedOffset: Int, reset: Bool, request: UUID) async {
        guard request == activeRequest else { return }
        if reset { loading = true } else { loadingMore = true }
        defer {
            if request == activeRequest {
                loading = false
                loadingMore = false
            }
        }
        do {
            let client = try GalleryAlbumClient(settings: model.settings)
            let page: GalleryLibraryPage
            if trashOnly {
                page = try await client.listTrashPage(offset: requestedOffset, search: search)
            } else if let selectedAlbumID {
                page = try await client.listAlbumLibraryPage(
                    albumId: selectedAlbumID,
                    offset: requestedOffset,
                    search: search,
                    month: selectedMonth
                )
            } else {
                page = try await client.listLibraryPage(offset: requestedOffset, search: search,
                                                        favorites: favoritesOnly, imagesOnly: imagesOnly,
                                                        videosOnly: videosOnly, recentOnly: recentOnly)
            }
            guard request == activeRequest else { return }
            albumTimeline = page.timeline
            if reset { files = page.items }
            else {
                let loaded = Set(files.map(\.id))
                files.append(contentsOf: page.items.filter { !loaded.contains($0.id) })
            }
            offset = page.nextOffset
            hasMore = page.hasMore
            error = ""
        } catch {
            guard request == activeRequest else { return }
            if case GalleryAlbumClientError.requestFailed(401, _) = error {
                self.error = "Your sign-in needs refreshing. Sign in again to load your library."
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    @MainActor private func loadMore() {
        guard hasMore, !loading, !loadingMore else { return }
        let request = activeRequest
        Task { await loadPage(offset: offset, reset: false, request: request) }
    }

    @MainActor private func retry() {
        let request = UUID()
        activeRequest = request
        Task { await loadPage(offset: 0, reset: true, request: request) }
    }

    @MainActor private func toggleFavorite(_ file: GalleryLibraryItem) async -> String? {
        guard favoritePending[file.id] == nil, !impersonating else { return "Favorite is unavailable for this account." }
        let mutation = UUID()
        favoritePending[file.id] = mutation
        let expected = !(file.isFavorite ?? false)
        let currentSession = sessionIdentity
        defer { if favoritePending[file.id] == mutation { favoritePending[file.id] = nil } }
        do {
            let client = try GalleryAlbumClient(settings: model.settings)
            _ = try await client.setFavorite(expected, for: file.id)
            guard currentSession == sessionIdentity else { return nil }
            if favoritesOnly && !expected {
                files.removeAll { $0.id == file.id }
            } else if let index = files.firstIndex(where: { $0.id == file.id }) {
                files[index] = GalleryLibraryItem(
                    id: file.id, name: file.name, type: file.type, isFavorite: expected,
                    uploadedAt: file.uploadedAt, photoTakenAt: file.photoTakenAt,
                    sourceModifiedAt: file.sourceModifiedAt, sizeBytes: file.sizeBytes
                )
            }
            return nil
        } catch {
            guard currentSession == sessionIdentity else { return nil }
            if case GalleryAlbumClientError.unconfirmedMutation = error {
                return "The favorite update could not be confirmed. Refresh the library and try again."
            }
            return error.localizedDescription
        }
    }
}

private struct GalleryLibraryThumbnail: View {
    let settings: HanasandDesktopSettings
    let file: GalleryLibraryItem
    let sessionRevision: Int
    @Environment(\.desktopTheme) private var theme
    @State private var image: NSImage?
    @State private var error = ""
    @State private var attempt = 0

    var body: some View {
        ZStack {
            theme.card
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else if !error.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(theme.danger)
                    Text("Preview unavailable").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                    Button("Retry") { attempt += 1 }.buttonStyle(.link).font(.system(size: 10))
                }.padding(6)
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Loading image preview")
            }
        }
        .clipped()
        .task(id: "\(file.id)|\(sessionRevision)|\(attempt)") {
            image = nil; error = ""
            do {
                let bytes = try await GalleryAlbumClient(settings: settings).thumbnail(for: file.id)
                guard !Task.isCancelled else { return }
                guard let decoded = NSImage(data: bytes) else { throw GalleryAlbumClientError.invalidImage }
                image = decoded
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
        .accessibilityLabel("Private thumbnail for \(file.name ?? "image")")
    }
}

private struct GalleryLibraryPreview: View {
    let settings: HanasandDesktopSettings
    let file: GalleryLibraryItem
    let isFavorite: Bool
    let isSavingFavorite: Bool
    let onClose: () -> Void
    let onToggleFavorite: () async -> String?
    @Environment(\.desktopTheme) private var theme
    @State private var image: NSImage?
    @State private var video: NativeCDNFilePreview?
    @State private var error = ""
    @State private var loading = true
    @State private var attempt = 0
    @State private var favoriteError = ""

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(file.name ?? "Media preview").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                Spacer()
                Button {
                    Task { favoriteError = await onToggleFavorite() ?? "" }
                } label: {
                    Label(isFavorite ? "Favorited" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart")
                }
                .disabled(isSavingFavorite)
                Button("Close") { onClose() }.keyboardShortcut(.escape)
            }
            if !favoriteError.isEmpty {
                Text(favoriteError).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.danger)
            }
            Group {
                if file.type.hasPrefix("video/"), let video {
                    NativeVideoPreview(id: video.id, data: video.data,
                                       fileExtension: URL(fileURLWithPath: video.fileName).pathExtension)
                        .frame(maxWidth: .infinity, minHeight: 260, maxHeight: 640)
                } else if let image {
                    Image(nsImage: image).resizable().scaledToFit()
                } else if loading {
                    NativeEmptyState(title: file.type.hasPrefix("video/") ? "Loading video" : "Loading image",
                                     message: "Fetching the original through your authenticated CDN session.")
                } else {
                    VStack(spacing: 10) {
                        NativeEmptyState(title: "Preview unavailable", message: error.isEmpty ? "The CDN did not return supported media." : error)
                        Button("Retry") { attempt += 1 }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(18)
        .background(theme.background)
        .task(id: GalleryLibraryPreviewIdentity(
            fileID: file.id,
            session: GalleryAlbumSessionIdentity(settings: settings),
            attempt: attempt
        )) { await load() }
    }

    @MainActor private func load() async {
        loading = true; image = nil; video = nil; error = ""
        defer { loading = false }
        do {
            if file.type.hasPrefix("video/") {
                let client = try NativeCDNFilePreviewClient(baseURL: settings.cdnBaseURL.normalizedBaseURL,
                                                           userID: settings.userID,
                                                           token: settings.authToken)
                let loaded = try await client.load(id: file.id)
                guard !Task.isCancelled else { return }
                guard loaded.isVideo else { throw NativeCDNFilePreviewError.invalidResponse }
                video = loaded
            } else {
                let bytes = try await GalleryAlbumClient(settings: settings).originalImage(for: file.id)
                guard !Task.isCancelled else { return }
                guard let decoded = NSImage(data: bytes) else { throw GalleryAlbumClientError.invalidImage }
                image = decoded
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct GalleryLibraryQueryIdentity: Equatable {
    let search: String
    let collection: String
    let month: String
    let session: GalleryAlbumSessionIdentity
}

private struct GalleryLibraryPreviewIdentity: Equatable {
    let fileID: String
    let session: GalleryAlbumSessionIdentity
    let attempt: Int
}
