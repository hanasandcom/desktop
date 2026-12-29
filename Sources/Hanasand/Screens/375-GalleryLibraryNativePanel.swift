import AppKit
import ImageIO
import SwiftUI

enum GalleryLibraryPaginationPolicy {
    static func shouldLoadMore(
        hasMore: Bool,
        isLoading: Bool,
        isLoadingMore: Bool,
        hasError: Bool,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> Bool {
        hasMore && !isLoading && !isLoadingMore && !hasError && viewportHeight > 0 &&
            contentHeight <= viewportHeight + 300
    }
}

struct GalleryLibraryGroup: Identifiable, Equatable {
    let key: String
    let title: String
    let items: [GalleryLibraryItem]

    var id: String { key }
}

@MainActor
private final class GalleryLibraryScrollTracker: ObservableObject {
    private(set) var offset: CGFloat = 0
    @Published private(set) var buttons = (oldest: false, newest: false)

    func update(offset: CGFloat, content: CGFloat, viewport: CGFloat) {
        self.offset = offset
        let distance = content - viewport - max(0, -offset)
        let oldest = offset < -1 && distance >= 2200
        let newest = distance >= 1100
        guard oldest != buttons.oldest || newest != buttons.newest else { return }
        buttons = (oldest, newest)
    }
}

private struct GalleryLibraryJumpControls: View {
    @ObservedObject var tracker: GalleryLibraryScrollTracker
    @Environment(\.desktopTheme) private var theme
    let scrollToOldest: () -> Void
    let scrollToNewest: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if tracker.buttons.oldest {
                button("arrow.up", label: "Go to oldest photos", action: scrollToOldest)
            }
            if tracker.buttons.newest {
                button("arrow.down", label: "Go to newest photos", action: scrollToNewest)
            }
        }
        .padding(16)
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(theme.text)
                .frame(width: 42, height: 42)
                .background(theme.cardRaised.opacity(0.96), in: Circle())
                .overlay(Circle().stroke(theme.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(LocalizedStringKey(label))
        .accessibilityLabel(label)
    }
}

struct GalleryLibraryNativePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
#if DEBUG
    private static var reviewCollection: String {
        let prefix = "--hanasand-review-route=gallery-"
        guard let route = CommandLine.arguments.first(where: { $0.hasPrefix(prefix) }) else { return "all" }
        let name = String(route.dropFirst(prefix.count))
        return ["recent", "images", "favorites", "videos", "trash"].contains(name) ? name : "all"
    }
    @State private var search = CommandLine.arguments.contains("--hanasand-review-route=gallery-no-matches") ? "fjord" : ""
    @State private var collection = GalleryLibraryNativePanel.reviewCollection
#else
    @State private var search = ""
    @State private var collection = "all"
#endif
    @State private var selectedMonth = ""
    @State private var albumTimeline: [GalleryAlbumMonth] = []
    @State private var albums: [GalleryAlbum] = []
    @State private var pinnedAlbumIDs: Set<String> = []
    @State private var renameAlbumTarget: GalleryAlbum?
    @State private var renameAlbumDraft = ""
    @State private var createAlbumRequested = false
    @State private var deleteAlbumTarget: GalleryAlbum?
    @State private var shareAlbumTarget: GalleryAlbum?
    @State private var albumError = ""
    @State private var files: [GalleryLibraryItem] = []
    @State private var groupedFiles: [GalleryLibraryGroup] = []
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
    @State private var galleryScrollTracker = GalleryLibraryScrollTracker()
    @State private var galleryContentHeight: CGFloat = 0
    @State private var galleryViewportHeight: CGFloat = 0
    @State private var hoveredAlbumID: String?

    private var shouldAutoLoadMore: Bool {
        GalleryLibraryPaginationPolicy.shouldLoadMore(
            hasMore: hasMore,
            isLoading: loading,
            isLoadingMore: loadingMore,
            hasError: !error.isEmpty,
            contentHeight: galleryContentHeight,
            viewportHeight: galleryViewportHeight
        )
    }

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
    private var orderedAlbums: [GalleryAlbum] {
        albums.sorted {
            if pinnedAlbumIDs.contains($0.id) != pinnedAlbumIDs.contains($1.id) {
                return pinnedAlbumIDs.contains($0.id)
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
    static func groupLibraryFiles(_ files: [GalleryLibraryItem], recent: Bool) -> [GalleryLibraryGroup] {
        let grouped = Dictionary(grouping: files) { file -> String in
            guard let date = libraryDate(for: file, recent: recent) else { return "recent" }
            return String(Calendar.current.dateComponents([.year, .month], from: date).year ?? 0)
                + "-" + String(format: "%02d", Calendar.current.dateComponents([.year, .month], from: date).month ?? 0)
        }
        return grouped.keys.sorted().map { key in
            let items = (grouped[key] ?? []).sorted {
                (libraryDate(for: $0, recent: recent) ?? .distantPast) < (libraryDate(for: $1, recent: recent) ?? .distantPast)
            }
            let title: String
            if key == "recent" { title = "Recently added" }
            else if let date = items.first.flatMap({ libraryDate(for: $0, recent: recent) }) {
                title = date.formatted(.dateTime.month(.wide).year())
            } else { title = key }
            return GalleryLibraryGroup(key: key, title: title, items: items)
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
                            ForEach(orderedAlbums) { album in
                                albumCollectionRow(album)
                            }
                            if albums.isEmpty && albumError.isEmpty {
                                Text("No albums yet").font(.system(size: 12)).foregroundStyle(theme.textTertiary)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                            }
                            Button {
                                renameAlbumTarget = nil
                                renameAlbumDraft = ""
                                createAlbumRequested = true
                            } label: {
                                Label("New album", systemImage: "plus")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                            if !albumError.isEmpty {
                                Text(LocalizedStringKey(albumError)).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                                ActionButton(title: "Retry albums", icon: "arrow.clockwise") { Task { await loadAlbums() } }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .modifier(ResizableSidebar(.images))
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            Text(selectedAlbumID.flatMap { id in albums.first(where: { $0.id == id })?.name }
                                 ?? (trashOnly ? "Trash" : collection == "all" ? "Library" : collection.capitalized))
                                .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.text)
                            Spacer(minLength: 8)
                            GallerySearchField(search: $search)
                                .frame(maxWidth: 380)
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
                        ScrollViewReader { galleryProxy in
                          ZStack(alignment: .bottomTrailing) {
                            ScrollView(.vertical) {
                            Color.clear.frame(height: 0)
                                .background(GeometryReader { geometry in
                                    Color.clear.preference(key: GalleryScrollOffsetPreferenceKey.self,
                                                           value: geometry.frame(in: .named("galleryScroll")).minY)
                                })
                            LazyVStack(alignment: .leading, spacing: 14) {
                                Color.clear.frame(height: 1).id("gallery-oldest-anchor")
                                if loadingMore {
                                    ProgressView("Loading older photos…").font(.system(size: 12)).padding(.vertical, 8)
                                }
                                if loading && files.isEmpty {
                                    NativeEmptyState(title: "Loading files", message: "Searching the signed-in account’s private CDN library.")
                                } else if files.isEmpty && error.isEmpty {
                                    NativeEmptyState(title: emptyTitle, message: emptyMessage)
                                } else {
                                    ForEach(groupedFiles) { group in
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
                                                                Button(LocalizedStringKey(restoring.contains(file.id) ? "Restoring…" : "Restore")) {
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
                                }
                                Color.clear.frame(height: 1).id("gallery-newest-anchor")
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .background(GeometryReader { geometry in
                                Color.clear.preference(key: GalleryContentHeightPreferenceKey.self, value: geometry.size.height)
                            })
                            }
                            .defaultScrollAnchor(.bottom)
                            .id(files.isEmpty)
                            .coordinateSpace(name: "galleryScroll")
                            .background(GeometryReader { geometry in
                                Color.clear.preference(key: GalleryViewportHeightPreferenceKey.self, value: geometry.size.height)
                            })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            GalleryLibraryJumpControls(
                                tracker: galleryScrollTracker,
                                scrollToOldest: {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        galleryProxy.scrollTo("gallery-oldest-anchor", anchor: .top)
                                    }
                                },
                                scrollToNewest: {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        galleryProxy.scrollTo("gallery-newest-anchor", anchor: .bottom)
                                    }
                                }
                            )
                          }
                          .frame(maxWidth: .infinity, maxHeight: .infinity)
                          .onPreferenceChange(GalleryScrollOffsetPreferenceKey.self) { newOffset in
                            let oldOffset = galleryScrollTracker.offset
                            galleryScrollTracker.update(offset: newOffset, content: galleryContentHeight, viewport: galleryViewportHeight)
                            guard oldOffset < 0, newOffset > oldOffset, newOffset >= -100 else { return }
                            loadMore()
                          }
                          .onPreferenceChange(GalleryContentHeightPreferenceKey.self) { height in
                            galleryContentHeight = height
                            galleryScrollTracker.update(offset: galleryScrollTracker.offset, content: galleryContentHeight, viewport: galleryViewportHeight)
                          }
                          .onPreferenceChange(GalleryViewportHeightPreferenceKey.self) { height in
                            galleryViewportHeight = height
                            galleryScrollTracker.update(offset: galleryScrollTracker.offset, content: galleryContentHeight, viewport: galleryViewportHeight)
                          }
                          .task(id: files.count) {
#if DEBUG
                            guard model.isVisualFixture, !files.isEmpty,
                                  CommandLine.arguments.contains("--hanasand-review-route=gallery-scrolled") else { return }
                            try? await Task.sleep(for: .milliseconds(150))
                            guard !Task.isCancelled else { return }
                            galleryProxy.scrollTo("gallery-oldest-anchor", anchor: .top)
#endif
                          }
                          .task(id: shouldAutoLoadMore ? offset : nil) {
                            guard shouldAutoLoadMore else { return }
                            try? await Task.sleep(for: .milliseconds(180))
                            guard !Task.isCancelled, shouldAutoLoadMore else { return }
                            loadMore()
                          }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: sessionIdentity) { if !model.isVisualFixture { await loadAlbums() } }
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
        .alert(renameAlbumTarget == nil ? "Create album" : "Rename album", isPresented: Binding(
            get: { renameAlbumTarget != nil || createAlbumRequested },
            set: { if !$0 { renameAlbumTarget = nil; createAlbumRequested = false } }
        )) {
            TextField("Album name", text: $renameAlbumDraft)
            Button(LocalizedStringKey(renameAlbumTarget == nil ? "Create" : "Save")) {
                if let target = renameAlbumTarget { Task { await renameAlbum(target) } }
                else { Task { await createAlbum() } }
            }
            Button("Cancel", role: .cancel) { renameAlbumTarget = nil; createAlbumRequested = false }
        }
        .confirmationDialog("Delete album?", isPresented: Binding(
            get: { deleteAlbumTarget != nil },
            set: { if !$0 { deleteAlbumTarget = nil } }
        ), titleVisibility: .visible) {
            Button("Delete album", role: .destructive) {
                if let target = deleteAlbumTarget { Task { await deleteAlbum(target) } }
            }
            Button("Cancel", role: .cancel) { deleteAlbumTarget = nil }
        } message: {
            Text("The album and its sharing access will be deleted. Original files stay in their owners’ libraries.")
        }
        .confirmationDialog("Share album?", isPresented: Binding(
            get: { shareAlbumTarget != nil },
            set: { if !$0 { shareAlbumTarget = nil } }
        ), titleVisibility: .visible) {
            Button("Create public link") {
                if let target = shareAlbumTarget { Task { await shareAlbum(target) } }
            }
            Button("Cancel", role: .cancel) { shareAlbumTarget = nil }
        } message: {
            Text("Anyone with the link can view every item in this album.")
        }
        .onChange(of: collection) { _, _ in
            selectedMonth = ""
            albumTimeline = []
        }
        .task(id: queryKey) {
#if !DEBUG
            guard !model.isVisualFixture else { return }
#endif
            sessionRevision += 1
            let request = UUID()
            activeRequest = request
            files = []; groupedFiles = []; offset = 0; hasMore = false; error = ""
            favoritePending = [:]
            preview = nil
            guard !impersonating, model.hasHanasandAuth else { return }
            if !search.isEmpty {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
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
            Label(LocalizedStringKey(title), systemImage: icon)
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

    private func albumCollectionRow(_ album: GalleryAlbum) -> some View {
        let isHovered = hoveredAlbumID == album.id
        return HStack(spacing: 2) {
            Button {
                collection = "album:\(album.id)"
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "rectangle.stack")
                        .frame(width: 16)
                    Text(album.name)
                        .lineLimit(isHovered ? 3 : 1)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: collection == "album:\(album.id)" ? .medium : .regular))
                .foregroundStyle(collection == "album:\(album.id)" ? theme.accent : theme.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(collection == "album:\(album.id)" ? theme.accentSoft : theme.cardRaised,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(loading || loadingMore)
            .accessibilityAddTraits(collection == "album:\(album.id)" ? .isSelected : [])

            if isHovered {
                Menu {
                    albumMenuActions(album)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(theme.textSecondary)
                        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .accessibilityLabel("Actions for \(album.name)")
            }
        }
        .onHover { hoveredAlbumID = $0 ? album.id : nil }
        .contextMenu { albumMenuActions(album) }
    }

    @ViewBuilder private func albumMenuActions(_ album: GalleryAlbum) -> some View {
        Button("Open album", systemImage: "rectangle.stack") {
            collection = "album:\(album.id)"
        }
        Button(LocalizedStringKey(pinnedAlbumIDs.contains(album.id) ? "Unpin album" : "Pin album"),
              systemImage: pinnedAlbumIDs.contains(album.id) ? "pin.slash" : "pin") {
            togglePinned(album)
        }
        if album.owner == model.userIDForRequests {
            Button("Rename…", systemImage: "pencil") {
                renameAlbumTarget = album
                renameAlbumDraft = album.name
            }
            Button(LocalizedStringKey(album.isPublic ? "Copy public link" : "Share…"), systemImage: "square.and.arrow.up") {
                if album.isPublic { Task { await copyPublicLink(album) } }
                else { shareAlbumTarget = album }
            }
            Divider()
            Button("Delete album…", systemImage: "trash", role: .destructive) {
                deleteAlbumTarget = album
            }
        }
    }

    private var pinnedAlbumsKey: String { "galleryLibraryPinnedAlbums.\(model.settings.userID)" }

    private func togglePinned(_ album: GalleryAlbum) {
        if pinnedAlbumIDs.contains(album.id) { pinnedAlbumIDs.remove(album.id) }
        else { pinnedAlbumIDs.insert(album.id) }
        UserDefaults.standard.set(Array(pinnedAlbumIDs), forKey: pinnedAlbumsKey)
    }

    @MainActor private func renameAlbum(_ album: GalleryAlbum) async {
        do {
            let renamed = try await GalleryAlbumClient(settings: model.settings)
                .renameAlbum(id: album.id, name: renameAlbumDraft)
            albums = albums.map { $0.id == renamed.id ? renamed : $0 }
            renameAlbumTarget = nil
            albumError = ""
        } catch {
            albumError = error.localizedDescription
        }
    }

    @MainActor private func createAlbum() async {
        do {
            let created = try await GalleryAlbumClient(settings: model.settings).createAlbum(name: renameAlbumDraft)
            albums.append(created)
            collection = "album:\(created.id)"
            createAlbumRequested = false
            renameAlbumDraft = ""
            albumError = ""
        } catch {
            albumError = error.localizedDescription
        }
    }

    @MainActor private func deleteAlbum(_ album: GalleryAlbum) async {
        do {
            let client = try GalleryAlbumClient(settings: model.settings)
            let detail = try await client.album(id: album.id)
            try await client.deleteAlbum(detail)
            albums.removeAll { $0.id == album.id }
            pinnedAlbumIDs.remove(album.id)
            UserDefaults.standard.set(Array(pinnedAlbumIDs), forKey: pinnedAlbumsKey)
            if selectedAlbumID == album.id { collection = "all" }
            deleteAlbumTarget = nil
            albumError = ""
        } catch {
            albumError = error.localizedDescription
        }
    }

    @MainActor private func shareAlbum(_ album: GalleryAlbum) async {
        shareAlbumTarget = nil
        do {
            let client = try GalleryAlbumClient(settings: model.settings)
            let detail = try await client.album(id: album.id)
            let settings = model.settings
            let revision = sessionRevision
            let scopeIsCurrent: @MainActor () -> Bool = {
                model.settings == settings && sessionRevision == revision && albums.contains(where: { $0.id == album.id })
            }
            let result = try await client.setPublicLink(true, for: detail, scopeIsCurrent: scopeIsCurrent)
            if let url = result.shareURL { NSPasteboard.general.setString(url.absoluteString, forType: .string) }
            if let updated = try? await client.listAlbums() { albums = updated }
            albumError = ""
        } catch {
            albumError = error.localizedDescription
        }
    }

    @MainActor private func copyPublicLink(_ album: GalleryAlbum) async {
        do {
            let client = try GalleryAlbumClient(settings: model.settings)
            guard let token = album.publicToken else { throw GalleryAlbumClientError.invalidPublicLink }
            let url = try client.publicAlbumURL(token: token)
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            albumError = ""
        } catch {
            albumError = error.localizedDescription
        }
    }

    @MainActor private func restore(_ file: GalleryLibraryItem) async {
        guard !restoring.contains(file.id) else { return }
        restoring.insert(file.id)
        defer { restoring.remove(file.id) }
        do {
            try await GalleryAlbumClient(settings: model.settings).restoreFromTrash(id: file.id)
            files.removeAll { $0.id == file.id }
            groupedFiles = Self.groupLibraryFiles(files, recent: recentOnly)
            error = ""
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(theme.textTertiary)
            .padding(.top, 14)
            .padding(.bottom, 3)
    }

    private func libraryThumbnail(_ file: GalleryLibraryItem) -> GalleryLibraryThumbnail {
        var thumbnail = GalleryLibraryThumbnail(settings: model.settings, file: file, sessionRevision: sessionRevision, trash: trashOnly)
#if DEBUG
        if model.isVisualFixture {
            thumbnail.fetch = { _, _, _ in
                guard let url = Bundle.module.url(forResource: "abstract", withExtension: "jpg") else {
                    throw GalleryAlbumClientError.invalidImage
                }
                return try Data(contentsOf: url, options: .mappedIfSafe)
            }
        }
#endif
        return thumbnail
    }

    private func libraryTile(_ file: GalleryLibraryItem) -> some View {
        Button {
            if file.type.hasPrefix("image/") || file.type.hasPrefix("video/") { preview = file }
            else { openFile(file) }
        } label: {
            Group {
                if file.type.hasPrefix("image/") || file.type.hasPrefix("video/") {
                    // The lazy grid owns visibility. A second viewport test can suppress the
                    // first load when the scroll view starts at its bottom anchor.
                    libraryThumbnail(file)
                        .overlay(alignment: .bottomTrailing) {
                            if file.type.hasPrefix("video/") {
                                Image(systemName: "video.fill").foregroundStyle(.white)
                                    .padding(6).background(.black.opacity(0.55), in: Capsule()).padding(8)
                            }
                        }
                } else {
                    ZStack {
                        theme.card
                        Image(systemName: "doc")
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
        pinnedAlbumIDs = Set(UserDefaults.standard.stringArray(forKey: pinnedAlbumsKey) ?? [])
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

#if DEBUG
    // Match DesktopSession's local two-page feed. Never request private CDN media.
    static func reviewPage(offset: Int) -> GalleryLibraryPage {
        let start = min(61, max(0, offset))
        let end = min(61, start + 60)
        let formatter = ISO8601DateFormatter()
        let items = (start..<end).map { index in
            GalleryLibraryItem(id: String(format: "review-photo-%03d", index),
                               name: "Review photo \(index + 1)", type: "image/jpeg", isFavorite: false,
                               uploadedAt: formatter.string(from: Date(timeIntervalSince1970: 1_795_996_800 - Double(index) * 86400)))
        }
        return GalleryLibraryPage(items: items, nextOffset: end, hasMore: end < 61)
    }
#endif

    @MainActor private func loadPage(offset requestedOffset: Int, reset: Bool, request: UUID) async {
        guard request == activeRequest else { return }
        if reset { loading = true } else { loadingMore = true }
#if DEBUG
        if model.isVisualFixture, CommandLine.arguments.contains("--hanasand-review-route=gallery-loading") {
            return
        }
#endif
        defer {
            if request == activeRequest {
                loading = false
                loadingMore = false
            }
        }
        do {
            let page: GalleryLibraryPage
            if model.isVisualFixture {
#if DEBUG
                if favoritesOnly || videosOnly || trashOnly || !search.isEmpty {
                    page = GalleryLibraryPage(items: [], nextOffset: 0, hasMore: false)
                } else {
                    page = Self.reviewPage(offset: requestedOffset)
                }
#else
                return
#endif
            } else {
                let client = try GalleryAlbumClient(settings: model.settings)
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
                                                            videosOnly: videosOnly, recentOnly: recentOnly,
                                                            pageSize: requestedOffset == 0 ? 24 : 60)
                }
            }
            guard request == activeRequest else { return }
            albumTimeline = page.timeline
            if reset { files = page.items }
            else {
                let loaded = Set(files.map(\.id))
                files.append(contentsOf: page.items.filter { !loaded.contains($0.id) })
            }
            groupedFiles = Self.groupLibraryFiles(files, recent: recentOnly)
            offset = page.nextOffset
            hasMore = page.hasMore
#if DEBUG
            if model.isVisualFixture {
                FileHandle.standardError.write(Data("GALLERY_REVIEW_COUNT=\(files.count)\n".utf8))
            }
#endif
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
        loadingMore = true
        let request = activeRequest
        Task { await loadPage(offset: offset, reset: false, request: request) }
    }

    @MainActor private func retry() {
        sessionRevision += 1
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
            groupedFiles = Self.groupLibraryFiles(files, recent: recentOnly)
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

struct GalleryLibraryThumbnail: View {
    let settings: HanasandDesktopSettings
    let file: GalleryLibraryItem
    let sessionRevision: Int
    let trash: Bool
    var fetch: (HanasandDesktopSettings, String, Bool) async throws -> Data = { settings, id, trash in
        try await GalleryAlbumClient(settings: settings).thumbnail(for: id, trash: trash)
    }
    @Environment(\.desktopTheme) private var theme
    @State private var image: NSImage?
    @State private var error = ""
    @State private var attempt = 0

    var body: some View {
        ZStack {
            theme.card
            if let image {
                GeometryReader { tile in
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: tile.size.width, height: tile.size.height)
                }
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
            let identity = GalleryAlbumSessionIdentity(settings: settings)
            var hasher = Hasher()
            hasher.combine(identity.cdnBaseURL)
            hasher.combine(identity.userID)
            hasher.combine(identity.authToken)
            hasher.combine(trash)
            let cacheKey = "\(hasher.finalize())|\(file.id)" as NSString
            if let cached = GalleryThumbnailImageCache.images.object(forKey: cacheKey) {
                image = cached
                return
            }
            do {
                let bytes = try await fetch(settings, file.id, trash)
                guard !Task.isCancelled else { return }
                let bitmap = await Task.detached(priority: .utility) {
                    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil as CGImage? }
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: 768
                    ] as CFDictionary)
                }.value
                guard !Task.isCancelled else { return }
                guard let bitmap else { throw GalleryAlbumClientError.invalidImage }
                let decoded = NSImage(cgImage: bitmap, size: .zero)
                GalleryThumbnailImageCache.images.setObject(decoded, forKey: cacheKey,
                                                            cost: bitmap.bytesPerRow * bitmap.height)
                image = decoded
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
        .accessibilityLabel("Private thumbnail for \(file.name ?? "image")")
    }
}

private enum GalleryThumbnailImageCache {
    static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 240
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()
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
                    Label(LocalizedStringKey(isFavorite ? "Favorited" : "Favorite"), systemImage: isFavorite ? "heart.fill" : "heart")
                }
                .disabled(isSavingFavorite)
                Button("Close") { onClose() }.keyboardShortcut(.escape)
            }
            if !favoriteError.isEmpty {
                Text(LocalizedStringKey(favoriteError)).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.danger)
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

private struct GalleryScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct GalleryContentHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct GalleryViewportHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
